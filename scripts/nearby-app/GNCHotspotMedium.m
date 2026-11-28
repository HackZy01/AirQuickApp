// App-only public HotspotConfiguration client. No SSID or credential logging.
#import "internal/platform/implementation/apple/Mediums/Hotspot/GNCHotspotMedium.h"
#import "internal/platform/implementation/apple/Mediums/WiFiCommon/GNCIPv4Address.h"
#import "internal/platform/implementation/apple/Mediums/WiFiCommon/GNCNWFramework.h"
#import <NetworkExtension/NetworkExtension.h>

#ifndef AQ_HOTSPOT_TIMEOUT_NSEC
#define AQ_HOTSPOT_TIMEOUT_NSEC (30LL * NSEC_PER_SEC)
#endif
// Production waits for the real deadline. A host fixture may inject a wait
// function to test timeout/late callbacks without scheduling-sensitive sleeps.
#ifndef AQ_HOTSPOT_WAIT
#define AQ_HOTSPOT_WAIT dispatch_semaphore_wait
#endif

// All state below is protected by the process-wide lock. In particular, a
// timed-out OS prompt stays busy until its actual completion handler returns.
@interface AQHotspotAttempt : NSObject
@property(nonatomic, copy) NSString *ssid;
@property(nonatomic, weak) GNCHotspotMedium *owner;
@property(nonatomic, strong) dispatch_semaphore_t done;
@property(nonatomic) BOOL abandoned;
@property(nonatomic) BOOL finished;
@property(nonatomic) BOOL succeeded;
@end
@implementation AQHotspotAttempt
@end

static NSLock *AQLock;
static AQHotspotAttempt *AQPending;
// A completed join is also exclusive: another medium must not switch Wi-Fi
// out from under the first transfer. Identity is non-retaining so dealloc can
// release the lease; both fields are protected by AQLock.
static void *AQActiveOwner;
static NSString *AQActiveSSID;
static NSString *const AQOwnedSSIDKey = @"AirQuickApp.transferHotspotSSID";
static void AQRemoveConfiguration(NSString *ssid) {
  [[NEHotspotConfigurationManager sharedManager] removeConfigurationForSSID:ssid];
  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  if ([[defaults objectForKey:AQOwnedSSIDKey] isEqual:ssid]) [defaults removeObjectForKey:AQOwnedSSIDKey];
}
static void AQInit(void) {
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    AQLock = [NSLock new];
    // Recover only our successful previous join, before any new lease starts.
    id ssid = [NSUserDefaults.standardUserDefaults objectForKey:AQOwnedSSIDKey];
    if ([ssid isKindOfClass:NSString.class] && [ssid lengthOfBytesUsingEncoding:NSUTF8StringEncoding] <= 32 && [ssid length] > 0) AQRemoveConfiguration(ssid);
    [NSUserDefaults.standardUserDefaults removeObjectForKey:AQOwnedSSIDKey];
  });
}
static BOOL AQValidCredentials(NSString *ssid, NSString *password) {
  if (![ssid isKindOfClass:NSString.class] || ![password isKindOfClass:NSString.class]) return NO;
  NSData *s = [ssid dataUsingEncoding:NSUTF8StringEncoding];
  NSData *p = [password dataUsingEncoding:NSUTF8StringEncoding];
  if (!s || s.length < 1 || s.length > 32 || !p || p.length < 8 || p.length > 63) return NO;
  const unsigned char *sb = s.bytes, *pb = p.bytes;
  for (NSUInteger i = 0; i < s.length; ++i) if (!sb[i]) return NO;
  for (NSUInteger i = 0; i < p.length; ++i) if (pb[i] < 0x20 || pb[i] > 0x7e) return NO;
  return YES;
}
bool AQHotspotHelperAvailable(void) { return true; }

@implementation GNCHotspotMedium {
  dispatch_queue_t _hotspotQueue;
  GNCNWFramework *_nwFramework;
  NSString *_ownedSSID;  // Access only with AQLock held.
}
- (instancetype)init { return [self initWithQueue:dispatch_get_main_queue()]; }
- (instancetype)initWithQueue:(dispatch_queue_t)queue {
  return [self initWithQueue:queue nwFramework:[[GNCNWFramework alloc] initWithPeerToPeer:NO]];
}
- (instancetype)initWithQueue:(dispatch_queue_t)queue nwFramework:(GNCNWFramework *)nwFramework {
  if ((self = [super init])) { AQInit(); _hotspotQueue = queue; _nwFramework = nwFramework; }
  return self;
}
- (BOOL)connectToWifiNetworkWithSSID:(NSString *)ssid password:(NSString *)password {
  return [self connectToWifiNetworkWithSSID:ssid password:password frequency:0];
}
- (BOOL)connectToWifiNetworkWithSSID:(NSString *)ssid password:(NSString *)password frequency:(NSInteger)frequency {
  (void)frequency;
  // NE callbacks may be delivered on main; never block that queue.
  if ([NSThread isMainThread] || !AQValidCredentials(ssid, password)) return NO;
  AQHotspotAttempt *op = [AQHotspotAttempt new];
  op.ssid = ssid; op.owner = self; op.done = dispatch_semaphore_create(0);
  [AQLock lock];
  if (AQPending || AQActiveOwner) { [AQLock unlock]; return NO; }
  AQPending = op;
  [AQLock unlock];
  NEHotspotConfiguration *config = [[NEHotspotConfiguration alloc] initWithSSID:ssid passphrase:password isWEP:NO];
  // joinOnce disconnects after 15 seconds in the background, even with runtime.
  config.joinOnce = NO;
  // shortcut: termination before the success journal relies on this TTL; shorten if the API permits it.
  config.lifeTimeInDays = @1;
  dispatch_async(dispatch_get_main_queue(), ^{
    [[NEHotspotConfigurationManager sharedManager] getConfiguredSSIDsWithCompletionHandler:^(NSArray<NSString *> *configured) {
      [AQLock lock];
      BOOL skip = op.abandoned || !op.owner || [configured containsObject:op.ssid];
      if (skip) {
        op.finished = YES;
        if (AQPending == op) AQPending = nil;
        [AQLock unlock]; dispatch_semaphore_signal(op.done); return;
      }
      [AQLock unlock];
      [[NEHotspotConfigurationManager sharedManager] applyConfiguration:config completionHandler:^(NSError *error) {
        [AQLock lock];
        GNCHotspotMedium *owner = op.owner;
        // AlreadyAssociated never establishes ownership, and must never remove
        // another configuration. A newly applied config is ours only on nil.
        BOOL applied = error == nil;
        BOOL already = error && [error.domain isEqualToString:NEHotspotConfigurationErrorDomain] && error.code == NEHotspotConfigurationErrorAlreadyAssociated;
        BOOL remove = applied && (op.abandoned || !owner);
        if (applied && !remove) {
          owner->_ownedSSID = op.ssid;
          [NSUserDefaults.standardUserDefaults setObject:op.ssid forKey:AQOwnedSSIDKey];
        }
        op.succeeded = !op.abandoned && owner && (applied || already);
        if (op.succeeded) {
          AQActiveOwner = (__bridge void *)owner;
          AQActiveSSID = op.ssid;
        }
        op.finished = YES;
        // A pending removal must complete before another operation can start.
        [AQLock unlock];
        if (remove) AQRemoveConfiguration(op.ssid);
        [AQLock lock]; if (AQPending == op) AQPending = nil; [AQLock unlock];
        dispatch_semaphore_signal(op.done);
      }];
    }];
  });
  (void)AQ_HOTSPOT_WAIT(op.done, dispatch_time(DISPATCH_TIME_NOW, AQ_HOTSPOT_TIMEOUT_NSEC));
  [AQLock lock];
  if (!op.finished) op.abandoned = YES;
  BOOL result = op.finished && op.succeeded;
  [AQLock unlock];
  return result;
}
- (void)disconnectToWifiNetworkWithSSID:(NSString *)ssid {
  AQInit();
  [AQLock lock];
  AQHotspotAttempt *op = AQPending;
  if (op.owner == self && [op.ssid isEqualToString:ssid] && !op.finished) {
    op.abandoned = YES;
    dispatch_semaphore_signal(op.done);
  }
  BOOL ownsLease = AQActiveOwner == (__bridge void *)self && [AQActiveSSID isEqualToString:ssid];
  NSString *owned = ownsLease ? _ownedSSID : nil;
  if (owned) {
    // Keep the process guard until removal has been submitted, so a new
    // attempt cannot install a same-name configuration between these steps.
    AQRemoveConfiguration(owned);
    _ownedSSID = nil;
  }
  if (ownsLease) { AQActiveOwner = NULL; AQActiveSSID = nil; }
  [AQLock unlock];
}
- (void)dealloc {
  AQInit(); [AQLock lock];
  if (AQPending.owner == self && !AQPending.finished) AQPending.abandoned = YES;
  NSString *owned = _ownedSSID; _ownedSSID = nil;
  if (owned) AQRemoveConfiguration(owned);
  if (AQActiveOwner == (__bridge void *)self) { AQActiveOwner = NULL; AQActiveSSID = nil; }
  [AQLock unlock];
}
- (NSString *)getCurrentWifiSSID { return nil; }
- (GNCNWFrameworkSocket *)connectToHost:(GNCIPv4Address *)host port:(NSInteger)port
                          cancelSource:(dispatch_source_t)cancelSource error:(NSError **)error {
  return [_nwFramework connectToHost:host port:port cancelSource:cancelSource queue:_hotspotQueue error:error];
}
@end
