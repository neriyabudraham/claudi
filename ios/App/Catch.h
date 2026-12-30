#import <Foundation/Foundation.h>
// Apple's sound engine raises, instead of returning an error, when a device comes or goes at the wrong moment. Swift cannot catch that, so it would end the whole app.
NSError * _Nullable caught(void (NS_NOESCAPE ^ _Nonnull go)(void));
