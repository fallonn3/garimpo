#import <WebKit/WebKit.h>

NS_ASSUME_NONNULL_BEGIN

/// As versões em Swift destas duas funções dependem de uma biblioteca que só existe no iOS 26.
/// Por aqui elas funcionam do iOS 17 em diante.
@interface WKWebView (Garimpo)
- (void)garimpoRoda:(NSString *)js dados:(NSDictionary<NSString *, id> *)dados pronto:(void (^)(id _Nullable valor, NSError *_Nullable erro))pronto NS_SWIFT_NAME(garimpoRoda(_:dados:pronto:));
- (void)garimpoPDF:(void (^)(NSData *_Nullable dados, NSError *_Nullable erro))pronto NS_SWIFT_NAME(garimpoPDF(_:));
@end

NS_ASSUME_NONNULL_END
