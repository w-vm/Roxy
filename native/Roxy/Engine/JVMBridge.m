#import "JVMBridge.h"
#include <jni.h>

static JavaVM *gVM = NULL;
static NSString *gErr = nil;

@interface JVMJob : NSObject
@property (copy) NSString *cls, *method, *home, *cp, *result;
@property (strong) dispatch_semaphore_t done;
@end
@implementation JVMJob
- (void)run {
    @autoreleasepool {
        JNIEnv *env = NULL;
        if (!gVM) {
            NSString *tmp = NSTemporaryDirectory();
            NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
            NSArray *opts = @[
                [@"-Djava.home=" stringByAppendingString:self.home],
                [@"-Djava.class.path=" stringByAppendingString:self.cp],
                [@"-Djava.io.tmpdir=" stringByAppendingString:tmp],
                [@"-Duser.home=" stringByAppendingString:docs],
                @"-Dfile.encoding=UTF-8", @"-Xmx384m", @"-Xss1m", @"-Xshare:off"
            ];
            JavaVMOption o[16];
            for (NSUInteger i = 0; i < opts.count; i++) o[i].optionString = (char *)[opts[i] UTF8String];
            JavaVMInitArgs a = { .version = JNI_VERSION_10, .nOptions = (jint)opts.count, .options = o, .ignoreUnrecognized = JNI_TRUE };
            jint rc = JNI_CreateJavaVM(&gVM, (void **)&env, &a);
            if (rc != JNI_OK) { self.result = [NSString stringWithFormat:@"JNI_CreateJavaVM failed: %d", rc]; dispatch_semaphore_signal(self.done); return; }
        } else {
            (*gVM)->AttachCurrentThread(gVM, (void **)&env, NULL);
        }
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
