#import <Foundation/Foundation.h>
#import "WXTelegramBubbleLayout.h"
#include <assert.h>
#include <math.h>

static void CheckLayout(CGRect bubble, CGRect text, CGRect line, CGSize time, CGSize cell, bool outgoing) {
    WXTelegramBubbleLayout layout = WXLayoutTelegramTimestamp(bubble, text, line, time, cell, outgoing);
    assert(layout.visible);
    assert(CGRectContainsRect(layout.bubble, layout.timestamp));
    CGRect shiftedLine = CGRectOffset(line, layout.textOffsetX, 0.0);
    if (layout.inlineTime) {
        assert(CGRectGetMinX(layout.timestamp) >= CGRectGetMaxX(shiftedLine) + 4.9);
    } else {
        assert(CGRectGetMinY(layout.timestamp) >= CGRectGetMaxY(text) + 2.9);
    }
    if (outgoing) {
        assert(fabs(CGRectGetMaxX(layout.bubble) - CGRectGetMaxX(bubble)) < 0.01);
    } else {
        assert(fabs(CGRectGetMinX(layout.bubble) - CGRectGetMinX(bubble)) < 0.01);
    }
    // Stateless geometry: repeated layout of the same natural message is stable.
    WXTelegramBubbleLayout again = WXLayoutTelegramTimestamp(bubble, text, line, time, cell, outgoing);
    assert(CGRectEqualToRect(layout.bubble, again.bubble));
}

int main(void) {
    @autoreleasepool {
        CGSize time = CGSizeMake(42, 14);
        CGSize cell = CGSizeMake(390, 120);
        CheckLayout(CGRectMake(55, 5, 65, 36), CGRectMake(67, 12, 40, 20), CGRectMake(67, 12, 40, 20), time, cell, false);
        CheckLayout(CGRectMake(270, 5, 65, 36), CGRectMake(282, 12, 40, 20), CGRectMake(282, 12, 40, 20), time, cell, true);
        // Long last line needs a real footer, with enough cell height reserved.
        CheckLayout(CGRectMake(55, 5, 280, 75), CGRectMake(67, 12, 256, 60), CGRectMake(67, 52, 256, 20), time, cell, false);
        CheckLayout(CGRectMake(55, 5, 280, 75), CGRectMake(67, 12, 256, 60), CGRectMake(67, 52, 256, 20), time, cell, true);
        // Short last line can share the existing bubble's last line.
        CheckLayout(CGRectMake(55, 5, 280, 75), CGRectMake(67, 12, 256, 60), CGRectMake(67, 52, 70, 20), time, cell, false);
        // No available footer: suppress time instead of covering message content.
        WXTelegramBubbleLayout clipped = WXLayoutTelegramTimestamp(CGRectMake(55, 5, 280, 75), CGRectMake(67, 12, 256, 60), CGRectMake(67, 52, 256, 20), time, CGSizeMake(390, 80), false);
        assert(!clipped.visible);
        assert(!WXLayoutTelegramTimestamp(CGRectZero, CGRectZero, CGRectZero, time, cell, false).visible);
        // Sweep phone/tablet widths, font sizes and both message directions.
        for (int width = 320; width <= 1024; width += 32) {
            for (int font = 11; font <= 24; font++) {
                for (int outgoing = 0; outgoing <= 1; outgoing++) {
                    CGFloat bubbleX = outgoing ? width - 120 : 55;
                    CheckLayout(CGRectMake(bubbleX, 5, 65, 40), CGRectMake(bubbleX + 12, 12, 40, 24), CGRectMake(bubbleX + 12, 12, 40, 24), CGSizeMake(font * 4, font + 3), CGSizeMake(width, 120), outgoing);
                }
            }
        }
        NSLog(@"Telegram bubble layout regression checks passed");
    }
    return 0;
}
