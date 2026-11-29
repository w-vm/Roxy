#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
/// Starts the embedded OpenJDK (zero/interpreter) once and calls `static String <cls>.<method>()`.
@interface JVMBridge : NSObject
+ (NSString *)callStaticString:(NSString *)cls method:(NSString *)method
                      javaHome:(NSString *)home classPath:(NSString *)classPath;
+ (NSString *)lastLog;
+ (void)clearLog;
@end
NS_ASSUME_NONNULL_END
