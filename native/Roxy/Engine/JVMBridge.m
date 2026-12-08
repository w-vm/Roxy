#import "JVMBridge.h"
#include <jni.h>

#include <signal.h>
#include <unistd.h>
#include <fcntl.h>
#include <stdio.h>
#include <execinfo.h>
#include <mach/mach.h>
#include <os/proc.h>
#include <mach/exception.h>
#include <pthread.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <sys/ucontext.h>

static JavaVM *gVM = NULL;
static char gLogPath[1024];
static int gLogFd = -1;

static NSString *LogDir(void) {
    return NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
}
static void JLog(NSString *m) {
    if (gLogFd < 0) return;
    NSString *line = [NSString stringWithFormat:@"[%.2f] %@\n", [NSDate timeIntervalSinceReferenceDate] - (long)([NSDate timeIntervalSinceReferenceDate] / 1000) * 1000, m];
    const char *u = line.UTF8String; write(gLogFd, u, strlen(u)); fsync(gLogFd);
}
static void crashHandler(int sig) {
    const char *msg = "!! fatal signal received (see number below)\n";
    if (gLogFd >= 0) { write(gLogFd, msg, strlen(msg)); char b[32]; int n = snprintf(b, sizeof b, "signal=%d\n", sig); write(gLogFd, b, n); fsync(gLogFd); }
    signal(sig, SIG_DFL); raise(sig);
}
static void segvHandler(int sig, siginfo_t *si, void *ctx) {
    if (gLogFd >= 0) {
        char b[96]; int n = snprintf(b, sizeof b, "!! SIGNAL %d addr=%p code=%d\n", sig, si ? si->si_addr : 0, si ? si->si_code : 0);
        write(gLogFd, b, n);
        void *bt[24]; int c = backtrace(bt, 24); backtrace_symbols_fd(bt, c, gLogFd); fsync(gLogFd);
    }
    signal(sig, SIG_DFL); raise(sig);
}
static void memMonitor(void) {
    for (int i = 0; i < 400; i++) {
        task_vm_info_data_t info; mach_msg_type_number_t cnt = TASK_VM_INFO_COUNT;
        if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &cnt) == KERN_SUCCESS)
            JLog([NSString stringWithFormat:@"mem footprint=%lluMB avail=%zuMB virt=%lluMB", info.phys_footprint >> 20, os_proc_available_memory() >> 20, info.virtual_size >> 20]);
        usleep(i < 20 ? 100000 : 5000000);
    }
}
static mach_port_t gExcPort = MACH_PORT_NULL;
static void *excThread(void *arg) {
    struct { mach_msg_header_t head; mach_msg_body_t body; mach_msg_port_descriptor_t thread, task; NDR_record_t ndr;
             exception_type_t exception; mach_msg_type_number_t codeCnt; int64_t code[4]; char pad[512]; } req;
    struct { mach_msg_header_t head; NDR_record_t ndr; kern_return_t ret; } rep;
    int logged = 0;
    for (;;) {
        memset(&req, 0, sizeof req);
        kern_return_t kr = mach_msg(&req.head, MACH_RCV_MSG, 0, sizeof req, gExcPort, MACH_MSG_TIMEOUT_NONE, MACH_PORT_NULL);
        if (kr != KERN_SUCCESS) continue;
        if (logged++ < 40) {
            arm_thread_state64_t st; mach_msg_type_number_t cnt = ARM_THREAD_STATE64_COUNT; uint64_t pc = 0, lr = 0, fp = 0;
            if (thread_get_state(req.thread.name, ARM_THREAD_STATE64, (thread_state_t)&st, &cnt) == KERN_SUCCESS) {
                pc = arm_thread_state64_get_pc(st); lr = arm_thread_state64_get_lr(st); fp = arm_thread_state64_get_fp(st);
            }
            Dl_info di; memset(&di, 0, sizeof di); dladdr((void *)pc, &di);
            JLog([NSString stringWithFormat:@"!! MACH EXC type=%d code0=%lld code1=%lld pc=0x%llx lr=0x%llx sym=%s img=%s slide=0x%lx",
                  req.exception, req.code[0], req.code[1], pc, lr, di.dli_sname ?: "?", di.dli_fname ? strrchr(di.dli_fname, '/') + 1 : "?",
                  (long)_dyld_get_image_vmaddr_slide(0)]);
        }
        memset(&rep, 0, sizeof rep);
        rep.head.msgh_bits = MACH_MSGH_BITS(MACH_MSGH_BITS_REMOTE(req.head.msgh_bits), 0);
        rep.head.msgh_remote_port = req.head.msgh_remote_port; rep.head.msgh_size = sizeof rep;
        rep.head.msgh_id = req.head.msgh_id + 100; rep.ndr = NDR_record; rep.ret = KERN_FAILURE; // pass on to normal signal path
        mach_msg(&rep.head, MACH_SEND_MSG, sizeof rep, 0, MACH_PORT_NULL, MACH_MSG_TIMEOUT_NONE, MACH_PORT_NULL);
    }
    return NULL;
}
static void installMachHandler(void) {
    if (mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &gExcPort) != KERN_SUCCESS) return;
    mach_port_insert_right(mach_task_self(), gExcPort, gExcPort, MACH_MSG_TYPE_MAKE_SEND);
    kern_return_t kr = task_set_exception_ports(mach_task_self(),
        EXC_MASK_BAD_ACCESS | EXC_MASK_BAD_INSTRUCTION | EXC_MASK_ARITHMETIC | EXC_MASK_BREAKPOINT | EXC_MASK_GUARD,
        gExcPort, EXCEPTION_DEFAULT | MACH_EXCEPTION_CODES, THREAD_STATE_NONE);
    JLog([NSString stringWithFormat:@"mach exception handler installed kr=%d", kr]);
    pthread_t t; pthread_create(&t, NULL, excThread, NULL); pthread_detach(t);
}
static struct sigaction gOldSig[32];
static void chainHandler(int sig, siginfo_t *si, void *ctx) {
    if (gLogFd >= 0) {
        uint64_t pc = 0, lr = 0, sp = 0;
        ucontext_t *uc = (ucontext_t *)ctx;
        if (uc && uc->uc_mcontext) {
            pc = arm_thread_state64_get_pc(uc->uc_mcontext->__ss);
            lr = arm_thread_state64_get_lr(uc->uc_mcontext->__ss);
            sp = arm_thread_state64_get_sp(uc->uc_mcontext->__ss);
        }
        Dl_info a, b; memset(&a, 0, sizeof a); memset(&b, 0, sizeof b);
        dladdr((void *)pc, &a); dladdr((void *)lr, &b);
        char buf[700];
        int n = snprintf(buf, sizeof buf, "!! SIG %d code=%d addr=%p pc=%p(%s) lr=%p(%s) sp=%p\n", sig, si ? si->si_code : 0,
                         si ? si->si_addr : 0, (void *)pc, a.dli_sname ?: "?", (void *)lr, b.dli_sname ?: "?", (void *)sp);
        write(gLogFd, buf, n); fsync(gLogFd);
    }
    struct sigaction *o = &gOldSig[sig];
    if (o->sa_flags & SA_SIGINFO) { o->sa_sigaction(sig, si, ctx); return; }
    if (o->sa_handler != SIG_DFL && o->sa_handler != SIG_IGN) { o->sa_handler(sig); return; }
    signal(sig, SIG_DFL); raise(sig);
}
/// HotSpot (zero) crashes with ShouldNotCall() on ANY signal that reaches its handler, even harmless SIGPIPE
/// (socket write after the client hung up). Take SIGPIPE/SIGXFSZ away from it and log the real fatal signals.
static void hardenSignalsAfterVMStart(void) {
    signal(SIGPIPE, SIG_IGN);
    signal(SIGXFSZ, SIG_IGN);
    int sigs[4] = { SIGSEGV, SIGBUS, SIGILL, SIGFPE };
    for (int i = 0; i < 4; i++) {
        struct sigaction sa; memset(&sa, 0, sizeof sa);
        sa.sa_sigaction = chainHandler; sa.sa_flags = SA_SIGINFO | SA_NODEFER; sigemptyset(&sa.sa_mask);
        sigaction(sigs[i], &sa, &gOldSig[sigs[i]]);
    }
    JLog(@"signal hardening installed (SIGPIPE ignored)");
}
static void exitHandler(void) { JLog(@"!! exit() called (process is terminating)"); }
static void setupLog(void) {
    if (gLogFd >= 0) return;
    snprintf(gLogPath, sizeof gLogPath, "%s/jvm.log", LogDir().UTF8String);
    gLogFd = open(gLogPath, O_WRONLY | O_CREAT | O_APPEND, 0644);
    freopen(gLogPath, "a", stderr); freopen(gLogPath, "a", stdout);
    setvbuf(stderr, NULL, _IONBF, 0); setvbuf(stdout, NULL, _IONBF, 0);
    signal(SIGABRT, crashHandler); signal(SIGILL, crashHandler);
    struct sigaction sa; memset(&sa, 0, sizeof sa); sa.sa_sigaction = segvHandler; sa.sa_flags = SA_SIGINFO;
    sigaction(SIGSEGV, &sa, NULL); sigaction(SIGBUS, &sa, NULL);
    sigaction(SIGTRAP, &sa, NULL); sigaction(SIGFPE, &sa, NULL); sigaction(SIGSYS, &sa, NULL);
    atexit(exitHandler);
    installMachHandler();
}

@interface JVMJob : NSObject
@property (copy) NSString *cls, *method, *home, *cp, *result;
@property (strong) dispatch_semaphore_t done;
@end
@implementation JVMJob
- (void)run {
    @autoreleasepool {
        JNIEnv *env = NULL;
        setupLog();
        static NSObject *vmLock; static dispatch_once_t once; dispatch_once(&once, ^{ vmLock = [NSObject new]; });
        JLog([NSString stringWithFormat:@"--- run %@.%@ ---", self.cls, self.method]);
        NSFileManager *fm = NSFileManager.defaultManager;
        JLog([NSString stringWithFormat:@"java.home=%@ exists=%d modules/java.base=%d lib=%d conf=%d", self.home,
              [fm fileExistsAtPath:self.home], [fm fileExistsAtPath:[self.home stringByAppendingString:@"/modules/java.base"]],
              [fm fileExistsAtPath:[self.home stringByAppendingString:@"/lib"]], [fm fileExistsAtPath:[self.home stringByAppendingString:@"/conf"]]]);
        JLog([NSString stringWithFormat:@"classpath=%@ exists=%d", self.cp, [fm fileExistsAtPath:self.cp]]);
        @synchronized (vmLock) { // never create the VM from two threads at once
        if (!gVM) {
            NSString *tmp = NSTemporaryDirectory();
            NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
            NSArray *opts = @[
                [@"-Djava.home=" stringByAppendingString:self.home],
                [@"-Djava.class.path=" stringByAppendingString:self.cp],
                [@"-Djava.io.tmpdir=" stringByAppendingString:tmp],
                [@"-Duser.home=" stringByAppendingString:docs],
                @"-Dfile.encoding=UTF-8", @"-Xms256m", @"-Xmn128m", @"-Xmx1024m", @"--enable-final-field-mutation=ALL-UNNAMED", @"-XX:+UnlockDiagnosticVMOptions", @"-XX:-BytecodeVerificationRemote", @"-Xss2m", @"-Djava.awt.headless=true", @"-Djava.net.preferIPv4Stack=true", @"-Xshare:off",
                @"-XX:MaxMetaspaceSize=384m", @"-XX:CompressedClassSpaceSize=128m", @"-XX:ReservedCodeCacheSize=16m",
                @"-XX:+UseSerialGC", @"-XX:-UsePerfData", @"-XX:+DisplayVMOutputToStderr",
                [@"-XX:ErrorFile=" stringByAppendingString:[docs stringByAppendingString:@"/hs_err.log"]],
                @"-Xlog:all=warning:stderr"
            ];
            JLog(@"calling JNI_CreateJavaVM");
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ memMonitor(); });
            JavaVMOption o[32];
            for (NSUInteger i = 0; i < opts.count; i++) o[i].optionString = (char *)[opts[i] UTF8String];
            JavaVMInitArgs a = { .version = JNI_VERSION_10, .nOptions = (jint)opts.count, .options = o, .ignoreUnrecognized = JNI_TRUE };
            jint rc = JNI_CreateJavaVM(&gVM, (void **)&env, &a);
            JLog([NSString stringWithFormat:@"JNI_CreateJavaVM returned %d", rc]);
            if (rc == JNI_OK) hardenSignalsAfterVMStart();
            if (rc != JNI_OK) { self.result = [NSString stringWithFormat:@"JNI_CreateJavaVM failed: %d", rc]; dispatch_semaphore_signal(self.done); return; }
        } else {
            (*gVM)->AttachCurrentThread(gVM, (void **)&env, NULL);
        }
        } // @synchronized
        JLog(@"VM ready, calling Java method");
        jclass c = (*env)->FindClass(env, [[self.cls stringByReplacingOccurrencesOfString:@"." withString:@"/"] UTF8String]);
        if (!c) { (*env)->ExceptionClear(env); self.result = @"class not found"; dispatch_semaphore_signal(self.done); return; }
        jmethodID m = (*env)->GetStaticMethodID(env, c, [self.method UTF8String], "()Ljava/lang/String;");
        if (!m) { (*env)->ExceptionClear(env); self.result = @"method not found"; dispatch_semaphore_signal(self.done); return; }
        jstring s = (jstring)(*env)->CallStaticObjectMethod(env, c, m);
        if ((*env)->ExceptionCheck(env)) { (*env)->ExceptionDescribe(env); (*env)->ExceptionClear(env); self.result = @"java exception"; }
        else if (s) { const char *u = (*env)->GetStringUTFChars(env, s, NULL); self.result = [NSString stringWithUTF8String:u]; (*env)->ReleaseStringUTFChars(env, s, u); }
        else self.result = @"null";
        dispatch_semaphore_signal(self.done);
    }
}
@end

@implementation JVMBridge
+ (NSString *)lastLog {
    NSString *p = [LogDir() stringByAppendingPathComponent:@"jvm.log"];
    NSString *t = [NSString stringWithContentsOfFile:p encoding:NSUTF8StringEncoding error:nil] ?: @"";
    NSMutableArray *rest = [NSMutableArray array], *errs = [NSMutableArray array];
    for (NSString *l in [t componentsSeparatedByString:@"\n"]) {
        if ([l containsString:@"mem footprint"]) continue;
        [rest addObject:l];
        if ([l hasPrefix:@"Caused by"] || [l containsString:@"Exception"] || [l containsString:@"Error:"] || [l containsString:@" ERROR "] || [l hasPrefix:@"!!"] || [l hasPrefix:@"RXL "])
            if (![errs containsObject:l]) [errs addObject:l];
    }
    NSArray *eTail = errs.count > 25 ? [errs subarrayWithRange:NSMakeRange(errs.count - 25, 25)] : errs;
    NSArray *rTail = rest.count > 45 ? [rest subarrayWithRange:NSMakeRange(rest.count - 45, 45)] : rest;
    NSString *out = [NSString stringWithFormat:@"== ERRORS ==\n%@\n\n== LOG TAIL ==\n%@", [eTail componentsJoinedByString:@"\n"], [rTail componentsJoinedByString:@"\n"]];
    NSString *h = [LogDir() stringByAppendingPathComponent:@"hs_err.log"];
    NSString *e = [NSString stringWithContentsOfFile:h encoding:NSUTF8StringEncoding error:nil];
    if (e.length) out = [out stringByAppendingFormat:@"\n=== hs_err.log ===\n%@", [e substringToIndex:MIN(1500, e.length)]];
    return out.length > 9000 ? [out substringToIndex:9000] : out;
}
+ (void)clearLog {
    NSString *d = LogDir();
    [NSFileManager.defaultManager removeItemAtPath:[d stringByAppendingPathComponent:@"jvm.log"] error:nil];
    [NSFileManager.defaultManager removeItemAtPath:[d stringByAppendingPathComponent:@"hs_err.log"] error:nil];
}
+ (NSString *)callStaticString:(NSString *)cls method:(NSString *)method javaHome:(NSString *)home classPath:(NSString *)classPath {
    JVMJob *j = [JVMJob new];
    j.cls = cls; j.method = method; j.home = home; j.cp = classPath; j.done = dispatch_semaphore_create(0);
    NSThread *t = [[NSThread alloc] initWithTarget:j selector:@selector(run) object:nil];
    t.stackSize = 16 * 1024 * 1024;   // HotSpot wants a big main-thread stack
    [t start];
    dispatch_semaphore_wait(j.done, DISPATCH_TIME_FOREVER);
    return j.result ?: @"no result";
}
@end

// HotSpot (zero, iOS) references W^X helpers that are only compiled for macOS; JIT is off
// on iOS so they can be no-ops. Names are the Itanium-mangled symbols libjvm.a expects.
int DefaultWXWriteMode = 0;
// os::_jit_exec_enabled is THREAD_LOCAL in HotSpot, so it must be a TLS variable here too (Mach-O TLV descriptor).
__attribute__((used)) __thread bool jvm_jit_exec_enabled __asm__("__ZN2os17_jit_exec_enabledE") = false;
void jvm_thread_wx_enable_write_impl(void) __asm__("__ZN2os27thread_wx_enable_write_implEv");
__attribute__((used)) void jvm_thread_wx_enable_write_impl(void) {}
