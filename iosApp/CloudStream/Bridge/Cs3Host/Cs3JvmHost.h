#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Hosts the embedded OpenJDK Zero VM that runs CloudStream (.cs3) extensions
/// in-process. One VM per app; requests and answers travel as JSON strings of
/// the CS3 engine protocol (see docs/EXTENSIONS.md).
///
/// Ported from SkyStream's cs3_engine Flutter plugin (Cs3EnginePlugin.m), with
/// the Flutter method channel replaced by an Objective-C block interface.
@interface Cs3JvmHost : NSObject

+ (instancetype)sharedHost;

/// Called on an engine thread whenever the engine emits an event (a JSON
/// object string). Always called on the main queue.
@property (nonatomic, copy, nullable) void (^eventHandler)(NSString *event);

/// Submits one request JSON string. The completion runs on the main queue with
/// the response JSON string (which may carry an "error" object). The first
/// submission creates the VM, so the first call can take a few seconds.
- (void)submitRequest:(NSString *)request
              dataDir:(NSString *)dataDir
           completion:(void (^)(NSString *response))completion;

@end

NS_ASSUME_NONNULL_END
