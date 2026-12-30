#import "Catch.h"
NSError *caught(void (NS_NOESCAPE ^go)(void)) {
  @try { go(); return nil; }
  @catch (NSException *e) { return [NSError errorWithDomain:@"claudi" code:10 userInfo:@{NSLocalizedDescriptionKey: e.reason ?: e.name}]; }
}
