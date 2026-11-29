#import <CoreGraphics/CoreGraphics.h>
#include <stdbool.h>

typedef struct {
    CGRect bubble;
    CGRect timestamp;
    CGFloat textOffsetX;
    bool visible;
    bool inlineTime;
} WXTelegramBubbleLayout;

// Coordinates are in the message cell; no native container is resized.
WXTelegramBubbleLayout WXLayoutTelegramTimestamp(CGRect bubble, CGRect text, CGRect lastLine,
                                                 CGSize timeSize, CGSize cellSize, bool outgoing);
