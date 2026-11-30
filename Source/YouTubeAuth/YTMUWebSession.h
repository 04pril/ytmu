#import <Foundation/Foundation.h>

NSDictionary *YTMUWebSessionRead(NSString *account);
BOOL YTMUWebSessionWrite(NSString *account, NSDictionary *session);
NSString *YTMUWebSID(NSString *cookie);
NSString *YTMUWebAuthorization(NSString *cookie, long long timestamp);
NSDictionary *YTMUWebSessionCapture(NSArray<NSHTTPCookie *> *cookies, NSDictionary *config);
