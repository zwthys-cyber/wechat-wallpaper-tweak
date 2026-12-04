#import <UIKit/UIKit.h>

// All geometry uses the message host's coordinates, never individual text runs.
@interface WXMessageLayoutInput : NSObject
@property CGRect nativeBubble;
@property CGRect content;
@property CGRect lastLine;
@property CGRect available;
@property CGSize metadataSize;
@property BOOL lastLineKnown;
@property BOOL outgoing;
@property BOOL overlayMedia;
@end
@interface WXMessageLayoutResult : NSObject
@property CGRect bubble;
@property CGRect metadata;
@property CGFloat contentShiftX;
@property BOOL inlineMetadata;
@property BOOL fits;
@property CGFloat requiredHeight;
@end
WXMessageLayoutResult *WXLayoutMessage(WXMessageLayoutInput *input);
UIBezierPath *WXMessageOutline(CGRect rect, BOOL outgoing, BOOL joinsPrevious, BOOL joinsNext);
