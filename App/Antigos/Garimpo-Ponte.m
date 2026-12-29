#import "Garimpo-Ponte.h"

@implementation WKWebView (Garimpo)
- (void)garimpoRoda:(NSString *)js dados:(NSDictionary<NSString *, id> *)dados pronto:(void (^)(id _Nullable, NSError *_Nullable))pronto {
    [self callAsyncJavaScript:js arguments:dados inFrame:nil inContentWorld:WKContentWorld.defaultClientWorld completionHandler:pronto];
}

- (void)garimpoPDF:(void (^)(NSData *_Nullable, NSError *_Nullable))pronto {
    [self createPDFWithConfiguration:nil completionHandler:pronto];
}
@end
