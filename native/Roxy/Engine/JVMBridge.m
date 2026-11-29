#import "JVMBridge.h"
#include <jni.h>

#include <signal.h>
#include <unistd.h>
#include <fcntl.h>
#include <stdio.h>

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
static void exitHandler(void) { JLog(@"!! exit() called (process is terminating)"); }
static void setupLog(void) {
    if (gLogFd >= 0) return;
    snprintf(gLogPath, sizeof gLogPath, "%s/jvm.log", LogDir().UTF8String);
    gLogFd = open(gLogPath, O_WRONLY | O_CREAT | O_APPEND, 0644);
    freopen(gLogPath, "a", stderr); freopen(gLogPath, "a", stdout);
    setvbuf(stderr, NULL, _IONBF, 0); setvbuf(stdout, NULL, _IONBF, 0);
    signal(SIGABRT, crashHandler); signal(SIGILL, crashHandler);
    atexit(exitHandler);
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
        JLog([NSString stringWithFormat:@"--- run %@.%@ ---", self.cls, self.method]);
        NSFileManager *fm = NSFileManager.defaultManager;
        JLog([NSString stringWithFormat:@"java.home=%@ exists=%d modules/java.base=%d lib=%d conf=%d", self.home,
              [fm fileExistsAtPath:self.home], [fm fileExistsAtPath:[self.home stringByAppendingString:@"/modules/java.base"]],
              [fm fileExistsAtPath:[self.home stringByAppendingString:@"/lib"]], [fm fileExistsAtPath:[self.home stringByAppendingString:@"/conf"]]]);
        JLog([NSString stringWithFormat:@"classpath=%@ exists=%d", self.cp, [fm fileExistsAtPath:self.cp]]);
        if (!gVM) {
            NSString *tmp = NSTemporaryDirectory();
            NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
            NSArray *opts = @[
                [@"-Djava.home=" stringByAppendingString:self.home],
                [@"-Djava.class.path=" stringByAppendingString:self.cp],
                [@"-Djava.io.tmpdir=" stringByAppendingString:tmp],
                [@"-Duser.home=" stringByAppendingString:docs],
                @"-Dfile.encoding=UTF-8", @"-Xmx384m", @"-Xss1m", @"-Xshare:off",
                @"-XX:+UseSerialGC", @"-XX:-UsePerfData", @"-XX:+DisplayVMOutputToStderr",
                [@"-XX:ErrorFile=" stringByAppendingString:[docs stringByAppendingString:@"/hs_err.log"]],
                @"-Xlog:all=warning:stderr", @"-Xlog:init=info:stderr"
            ];
            JLog(@"calling JNI_CreateJavaVM");
            JavaVMOption o[24];
            for (NSUInteger i = 0; i < opts.count; i++) o[i].optionString = (char *)[opts[i] UTF8String];
            JavaVMInitArgs a = { .version = JNI_VERSION_10, .nOptions = (jint)opts.count, .options = o, .ignoreUnrecognized = JNI_TRUE };
            jint rc = JNI_CreateJavaVM(&gVM, (void **)&env, &a);
            JLog([NSString stringWithFormat:@"JNI_CreateJavaVM returned %d", rc]);
            if (rc != JNI_OK) { self.result = [NSString stringWithFormat:@"JNI_CreateJavaVM failed: %d", rc]; dispatch_semaphore_signal(self.done); return; }
        } else {
            (*gVM)->AttachCurrentThread(gVM, (void **)&env, NULL);
        }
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
    NSString *h = [LogDir() stringByAppendingPathComponent:@"hs_err.log"];
    NSString *e = [NSString stringWithContentsOfFile:h encoding:NSUTF8StringEncoding error:nil];
    if (e.length) t = [t stringByAppendingFormat:@"\n=== hs_err.log (first 1500) ===\n%@", [e substringToIndex:MIN(1500, e.length)]];
    return t.length > 6000 ? [t substringFromIndex:t.length - 6000] : t;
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
__attribute__((used)) bool jvm_jit_exec_enabled __asm__("__ZN2os17_jit_exec_enabledE") = false;
void jvm_thread_wx_enable_write_impl(void) __asm__("__ZN2os27thread_wx_enable_write_implEv");
__attribute__((used)) void jvm_thread_wx_enable_write_impl(void) {}
