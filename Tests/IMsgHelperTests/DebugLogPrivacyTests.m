#import <Foundation/Foundation.h>
static Class privacyTestClass(NSString *name) {
    NSDictionary *classes = @{
        @"IMMessage": @"PrivacyMessage", @"IMChatRegistry": @"PrivacyRegistry",
        @"IMChatHistoryController": @"PrivacyHistory", @"IMMessagePartChatItem": @"PrivacyPart"
    };
    if (classes[name]) return NSClassFromString(classes[name]);
    if ([name hasPrefix:@"IM"] || [name hasPrefix:@"IDS"]) return Nil;
    return NSClassFromString(name);
}
#define NSClassFromString privacyTestClass
#import "../../Sources/IMsgHelper/IMsgInjected.m"
#undef NSClassFromString

static NSString *const kKnownText = @"the spare key is under the blue pot";
static NSString *const kKnownNumber = @"+33612345678";
static NSString *const kKnownChat = @"iMessage;-;+33612345678";
static NSString *const kKnownAddress = @"member@example.com";
static NSString *const kKnownFile = @"/Users/admin/Pictures/passport scan.jpg";
static NSString *const kParentGUID = @"0F4C1B7A-3D2E-4B5A-9C6D-7E8F90A1B2C3";

static id dispatchedMessage;
static NSUInteger failures;

@interface PrivacyMessage : NSObject
@property NSString *guid;
@property NSString *associatedGUID;
@end
@implementation PrivacyMessage
- (id)initWithText:(NSAttributedString *)text flags:(unsigned long long)flags {
    if ((self = [super init])) { self.guid = @"5A6B7C8D-1111-4222-8333-944455556666"; }
    return self;
}
- (id)initWithSender:(id)sender time:(NSDate *)time text:(NSAttributedString *)text
     messageSubject:(id)messageSubject fileTransferGUIDs:(NSArray *)transfers
              flags:(unsigned long long)flags error:(id)error guid:(NSString *)guid
            subject:(id)subject associatedMessageGUID:(NSString *)associatedGUID
 associatedMessageType:(long long)type associatedMessageRange:(NSRange)range
 messageSummaryInfo:(NSDictionary *)summary {
    self = [self initWithText:text flags:flags];
    self.associatedGUID = associatedGUID;
    return self;
}
@end

@interface PrivacyPart : NSObject
@property NSRange messagePartRange;
@property (weak) id messageItem;
@end
@implementation PrivacyPart
- (NSInteger)index { return 0; }
- (NSString *)text { return kKnownText; }
@end

@interface PrivacyBacking : NSObject
@property NSArray *parts;
@end
@implementation PrivacyBacking
- (NSArray *)_newChatItems { return self.parts; }
@end

@interface PrivacyParent : NSObject
@property PrivacyBacking *backing;
@end
@implementation PrivacyParent
- (id)_imMessageItem { return self.backing; }
- (NSAttributedString *)text { return [[NSAttributedString alloc] initWithString:kKnownText]; }
@end
static PrivacyParent *parent;

@interface PrivacyHistory : NSObject
@end
@implementation PrivacyHistory
+ (id)sharedInstance { return [self new]; }
- (void)loadMessageWithGUID:(NSString *)guid completionBlock:(void (^)(id))completion {
    completion([guid isEqual:kParentGUID] ? parent : nil);
}
@end

@interface PrivacyChat : NSObject
@end
@implementation PrivacyChat
- (NSString *)guid { return kKnownChat; }
- (NSString *)chatIdentifier { return kKnownNumber; }
- (void)setLocalUserIsTyping:(BOOL)typing {}
- (void)markAllMessagesAsRead {}
- (void)sendMessage:(id)message { dispatchedMessage = message; }
- (void)sendMessage:(id)message reason:(NSInteger)reason { [self sendMessage:message]; }
@end

@interface PrivacyRegistry : NSObject
@end
@implementation PrivacyRegistry
+ (id)sharedInstance { return [self new]; }
- (id)existingChatWithGUID:(NSString *)guid {
    return [guid isEqual:kKnownChat] ? [PrivacyChat new] : nil;
}
- (id)existingChatWithChatIdentifier:(NSString *)identifier {
    return [identifier isEqual:kKnownNumber] ? [PrivacyChat new] : nil;
}
- (NSArray *)allExistingChats { return @[]; }
@end

static void check(BOOL condition, NSString *message) {
    if (!condition) { fprintf(stderr, "FAIL: %s\n", message.UTF8String); failures++; }
}

static NSString *logText(void) {
    return [NSString stringWithContentsOfFile:kDebugLogFile encoding:NSUTF8StringEncoding
                                        error:nil] ?: @"";
}

static NSArray<NSString *> *memberDataIn(NSString *log) {
    NSMutableArray *found = [NSMutableArray array];
    for (NSString *known in @[kKnownText, kKnownNumber, @"33612345678", kKnownChat,
                              kKnownAddress, kKnownFile, @"passport scan.jpg"]) {
        if ([log containsString:known]) [found addObject:known];
    }
    return found;
}

int main(void) {
    @autoreleasepool {
        NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"imsg-log-privacy-%@", NSUUID.UUID.UUIDString]];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir
                                  withIntermediateDirectories:YES attributes:nil error:nil];
        kDebugLogFile = [dir stringByAppendingPathComponent:@".imsg-bridge.log"];
        kDebugLogRotated = [dir stringByAppendingPathComponent:@".imsg-bridge.log.1"];

        parent = [PrivacyParent new];
        parent.backing = [PrivacyBacking new];
        PrivacyPart *part = [PrivacyPart new];
        part.messagePartRange = NSMakeRange(0, kKnownText.length);
        part.messageItem = parent.backing;
        parent.backing.parts = @[part];

        check([logRef(kParentGUID) isEqual:kParentGUID], @"A message id is logged as it is");
        NSString *partRef = [@"p:0/" stringByAppendingString:kParentGUID];
        check([logRef(partRef) isEqual:partRef], @"A message part id is logged as it is");
        NSString *threadRef = [@"r:0:0:36:" stringByAppendingString:kParentGUID];
        check([logRef(threadRef) isEqual:threadRef], @"A thread id is logged as it is");
        check([logRef(nil) isEqual:@"(nil)"], @"A missing value is logged as missing");
        check([logRef(@{@"handle": kKnownNumber}) isEqual:@"<value>"],
              @"A dictionary of parameters is never printed");
        for (NSString *secret in @[kKnownText, kKnownNumber, kKnownChat, kKnownAddress, kKnownFile,
                                   [kKnownText stringByAppendingString:kParentGUID],
                                   [kParentGUID stringByAppendingString:@" and more"]]) {
            NSString *expected = [NSString stringWithFormat:@"<%lu chars>",
                                  (unsigned long)secret.length];
            check([logRef(secret) isEqual:expected],
                  @"Anything that is not an id is logged as its length only");
        }
        NSString *reason = logReason([NSString stringWithFormat:
            @"-[IMChat sendMessage:]: no handle for %@ or %@", kKnownNumber, kKnownAddress]);
        check([reason isEqual:@"-[IMChat sendMessage:]: no handle for <number> or <address>"],
              @"An exception reason keeps its wording and loses numbers and addresses");
        check(logReason([@"" stringByPaddingToLength:900 withString:@"x" startingAtIndex:0])
                  .length == 200, @"An exception reason is cut at 200 characters");

        NSString *systemLog = [dir stringByAppendingPathComponent:@"system-log.txt"];
        fflush(stderr);
        int savedStderr = dup(STDERR_FILENO);
        int systemLogFD = open(systemLog.UTF8String, O_WRONLY | O_CREAT | O_TRUNC, 0600);
        dup2(systemLogFD, STDERR_FILENO);
        close(systemLogFD);

        NSDictionary *liked = handleSendReaction(1, @{
            @"chatGuid": kKnownChat, @"selectedMessageGuid": kParentGUID,
            @"reactionType": @"like", @"partIndex": @0
        });
        check([liked[@"success"] boolValue] && dispatchedMessage != nil,
              @"The tapback is sent through the synthetic chat");
        handleTyping(2, @{@"handle": kKnownNumber, @"typing": @YES});
        handleTyping(3, @{@"handle": kKnownAddress, @"typing": @YES});
        handleRead(4, @{@"handle": kKnownNumber});
        handleStartTyping(5, @{@"chatGuid": kKnownChat});
        debugLog(@"prepareOutgoingTransfer: persistentPath=%@ filename=%@",
                 logRef(kKnownFile), logRef(kKnownFile.lastPathComponent));

        fflush(stderr);
        dup2(savedStderr, STDERR_FILENO);
        close(savedStderr);
        NSString *system = [NSString stringWithContentsOfFile:systemLog
                                                      encoding:NSUTF8StringEncoding error:nil];
        check([system containsString:@"[imsg-bridge] Marked all messages as read for <12 chars>"],
              @"The system log line carries the length of the handle");
        check(memberDataIn(system).count == 0,
              @"No member text, number, address or file name reaches the system log");
        [[NSFileManager defaultManager] removeItemAtPath:systemLog error:nil];

        NSString *log = logText();
        NSString *idOnly = [NSString stringWithFormat:
            @"handleSendReaction: target=p:0/%@ type=2001 range={0,%lu} bodyLength=%lu",
            kParentGUID, (unsigned long)kKnownText.length,
            (unsigned long)(kKnownText.length + @"Liked “”".length)];
        check([log containsString:idOnly],
              @"The tapback line carries the id of the message answered and the length of its text");
        check([log containsString:@"handleTyping: enter handle=<12 chars>"],
              @"The typing line carries the length of the handle");
        check([log containsString:@"handleRead: enter handle=<12 chars>"],
              @"The read line carries the length of the handle");
        check([log containsString:@"handleStartTyping: chatGuid=<23 chars>"],
              @"The start typing line carries the length of the chat id");
        check(memberDataIn(log).count == 0,
              [NSString stringWithFormat:@"No member text, number, address or file name reaches "
                  @"the log; found %lu", (unsigned long)memberDataIn(log).count]);
        check(memberDataIn(idOnly).count == 0, @"An id-only line is not reported as member data");

        debugLog(@"handleSendReaction: body=%@", [@"Liked " stringByAppendingString:kKnownText]);
        check([memberDataIn(logText()) isEqual:@[kKnownText]],
              @"A line that writes the text of the message answered is reported");
        debugLog(@"handleTyping: enter handle=%@ params=%@", kKnownNumber,
                 @{@"handle": kKnownNumber});
        check([memberDataIn(logText()) containsObject:kKnownNumber],
              @"A line that writes a member's number is reported");

        truncate(kDebugLogFile.UTF8String, (off_t)kDebugLogRotateBytes);
        debugLog(@"after rotation");
        NSDictionary *rotated = [[NSFileManager defaultManager]
            attributesOfItemAtPath:kDebugLogRotated error:nil];
        NSDictionary *current = [[NSFileManager defaultManager]
            attributesOfItemAtPath:kDebugLogFile error:nil];
        check([rotated fileSize] == kDebugLogRotateBytes, @"A full log is moved aside");
        check([current fileSize] > 0 && [current fileSize] < 200, @"A fresh log starts after it");
        truncate(kDebugLogFile.UTF8String, (off_t)kDebugLogRotateBytes);
        debugLog(@"after second rotation");
        NSArray *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil];
        check(files.count == 2, @"Only one older log is kept");

        [[NSFileManager defaultManager] removeItemAtPath:dir error:nil];
        fprintf(stdout, "Debug log privacy tests: %lu failure(s)\n", (unsigned long)failures);
        return failures ? 1 : 0;
    }
}
