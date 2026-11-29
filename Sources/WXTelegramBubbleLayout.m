#import "WXTelegramBubbleLayout.h"
#include <math.h>

WXTelegramBubbleLayout WXLayoutTelegramTimestamp(CGRect bubble, CGRect text, CGRect lastLine,
                                                 CGSize timeSize, CGSize cellSize, bool outgoing) {
    WXTelegramBubbleLayout result = { .bubble = bubble };
    if (CGRectIsEmpty(bubble) || CGRectIsEmpty(text) || CGRectIsEmpty(lastLine) ||
        timeSize.width <= 0.0 || timeSize.height <= 0.0 ||
        !isfinite(timeSize.width) || !isfinite(timeSize.height)) {
        return result;
    }
    CGFloat rightInset = 14.0;
    CGFloat gap = 5.0;
    CGFloat leftInset = fmax(8.0, CGRectGetMinX(text) - CGRectGetMinX(bubble));
    CGFloat widthNeeded = CGRectGetMaxX(lastLine) - CGRectGetMinX(bubble) + gap + timeSize.width + rightInset;
    CGFloat available = outgoing ? CGRectGetMaxX(bubble) - 8.0 : cellSize.width - CGRectGetMinX(bubble) - 8.0;
    available = fmin(available, cellSize.width - 70.0);
    result.inlineTime = widthNeeded <= fmax(available, bubble.size.width);
    CGFloat delta = result.inlineTime ? fmax(0.0, widthNeeded - bubble.size.width) : 0.0;
    result.textOffsetX = outgoing ? -delta : 0.0;
    result.bubble.origin.x += result.textOffsetX;
    result.bubble.size.width += delta;
    CGFloat x = CGRectGetMaxX(result.bubble) - rightInset - timeSize.width;
    CGFloat y = result.inlineTime ? fmax(CGRectGetMinY(lastLine), CGRectGetMaxY(lastLine) - timeSize.height + 2.0)
                                  : CGRectGetMaxY(text) + 3.0;
    result.bubble.size.height = fmax(result.bubble.size.height, y + timeSize.height + 5.0 - CGRectGetMinY(result.bubble));
    result.timestamp = CGRectMake(x, y, timeSize.width, timeSize.height);
    result.visible = CGRectGetMinX(result.bubble) >= 0.0 &&
                     CGRectGetMaxX(result.bubble) <= cellSize.width &&
                     CGRectGetMaxY(result.bubble) <= cellSize.height - 1.0 &&
                     x >= CGRectGetMinX(result.bubble) + leftInset;
    return result;
}
