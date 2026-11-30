#import "YTMUWebSession.h"
#import <Security/Security.h>
#import <CommonCrypto/CommonDigest.h>

static NSDictionary *SessionQuery(NSString *account) {
    return @{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService:[(NSBundle.mainBundle.bundleIdentifier ?: @"YTMusicUltimate") stringByAppendingString:@".regular-youtube"],
        (__bridge id)kSecAttrAccount:account};
}
NSDictionary *YTMUWebSessionRead(NSString *account) {
    NSMutableDictionary *query = SessionQuery(account).mutableCopy;
    query[(__bridge id)kSecReturnData] = @YES;
    CFTypeRef result = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)query, &result) != errSecSuccess) return nil;
    NSData *data = CFBridgingRelease(result);
    id value = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}
BOOL YTMUWebSessionWrite(NSString *account, NSDictionary *session) {
    NSDictionary *query = SessionQuery(account);
    if (!session) { OSStatus status = SecItemDelete((__bridge CFDictionaryRef)query); return status == errSecSuccess || status == errSecItemNotFound; }
    NSData *data = [NSJSONSerialization dataWithJSONObject:session options:0 error:nil];
    if (!data) return NO;
    NSDictionary *attributes = @{(__bridge id)kSecValueData:data,
        (__bridge id)kSecAttrAccessible:(__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly};
    OSStatus status = SecItemUpdate((__bridge CFDictionaryRef)query, (__bridge CFDictionaryRef)attributes);
    if (status == errSecItemNotFound) {
        NSMutableDictionary *item = query.mutableCopy; [item addEntriesFromDictionary:attributes];
        status = SecItemAdd((__bridge CFDictionaryRef)item, NULL);
    }
    return status == errSecSuccess;
}
NSString *YTMUWebSID(NSString *cookie) {
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    for (NSString *part in [cookie componentsSeparatedByString:@";"]) {
        NSRange separator = [part rangeOfString:@"="]; if (separator.location == NSNotFound) continue;
        NSString *key = [[part substringToIndex:separator.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        NSString *value = [part substringFromIndex:separator.location + 1]; if (value.length) values[key] = value;
    }
    for (NSString *key in @[@"SAPISID", @"__Secure-3PAPISID", @"__Secure-1PAPISID"]) if (values[key]) return values[key];
    return nil;
}
NSString *YTMUWebAuthorization(NSString *cookie, long long timestamp) {
    NSString *sid = YTMUWebSID(cookie); if (!sid) return nil;
    NSData *data = [[NSString stringWithFormat:@"%lld %@ https://www.youtube.com", timestamp, sid] dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA1_DIGEST_LENGTH]; CC_SHA1(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *hash = [NSMutableString string]; for (NSUInteger i = 0; i < sizeof(digest); i++) [hash appendFormat:@"%02x", digest[i]];
    return [NSString stringWithFormat:@"SAPISIDHASH %lld_%@", timestamp, hash];
}
static NSString *SessionString(id value) { return [value isKindOfClass:NSString.class] && [value length] ? value : nil; }
NSDictionary *YTMUWebSessionCapture(NSArray<NSHTTPCookie *> *cookies, NSDictionary *config) {
    if (![config[@"loggedIn"] isEqual:@"true"]) return nil;
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    // Only cookies applicable to the actual www.youtube.com API endpoint.
    for (NSHTTPCookie *cookie in cookies) {
        NSString *domain = [cookie.domain.lowercaseString stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"."]];
        if (![@[@"youtube.com", @"www.youtube.com"] containsObject:domain] ||
            (cookie.expiresDate && cookie.expiresDate.timeIntervalSinceNow <= 0) ||
            ![@"/youtubei/v1/browse" hasPrefix:cookie.path ?: @"/"]) continue;
        values[cookie.name] = cookie.value;
    }
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *name in [values.allKeys sortedArrayUsingSelector:@selector(compare:)]) [parts addObject:[NSString stringWithFormat:@"%@=%@", name, values[name]]];
    NSString *header = [parts componentsJoinedByString:@"; "]; if (!YTMUWebSID(header)) return nil;
    NSMutableDictionary *session = [@{@"cookie":header, @"authUser":SessionString(config[@"authUser"]) ?: @"0"} mutableCopy];
    NSString *page = SessionString(config[@"pageId"]), *scope = SessionString(config[@"dataSyncId"]);
    if ([scope containsString:@"||"]) { NSArray *parts = [scope componentsSeparatedByString:@"||"]; scope = [parts.lastObject length] ? parts.lastObject : parts.firstObject; }
    if (page) session[@"pageId"] = page;
    if ((page ?: scope).length) session[@"dataSyncId"] = page ?: scope;
    if (SessionString(config[@"visitorData"])) session[@"visitorData"] = config[@"visitorData"];
    // A mobile landing page may advertise MWEB; never use its version with WEB requests.
    if ([@[@"WEB", @"1"] containsObject:config[@"clientName"]] && SessionString(config[@"clientVersion"])) session[@"clientVersion"] = config[@"clientVersion"];
    return session;
}
