#import "WXMessageLayout.h"
#import <math.h>
@implementation WXMessageLayoutInput @end
@implementation WXMessageLayoutResult @end

WXMessageLayoutResult *WXLayoutMessage(WXMessageLayoutInput *i) {
    WXMessageLayoutResult *r = [WXMessageLayoutResult new];
    CGRect bubble=CGRectZero, metadata=CGRectZero;
    if (CGRectIsEmpty(i.nativeBubble) || CGRectIsEmpty(i.available) || CGRectIsNull(i.content)) { r.bubble=bubble; r.metadata=metadata; return r; }
    CGFloat right = 9, bottom = 5, gap = 5;
    bubble = CGRectUnion(i.nativeBubble, CGRectInset(i.content, -11, -8));
    bubble.origin.x = MAX(CGRectGetMinX(i.available), bubble.origin.x);
    bubble.size.width = MIN(bubble.size.width, CGRectGetMaxX(i.available) - bubble.origin.x);
    CGSize m = i.metadataSize;
    if (m.width <= 0) { r.fits = CGRectContainsRect(i.available, bubble); r.bubble=bubble; r.metadata=metadata; return r; }
    if (i.overlayMedia) {
        bubble = i.nativeBubble;
        metadata = CGRectMake(CGRectGetMaxX(bubble)-right-m.width, CGRectGetMaxY(bubble)-bottom-m.height, m.width, m.height);
        r.fits = CGRectContainsRect(bubble, metadata); r.bubble=bubble; r.metadata=metadata; return r;
    }
    CGFloat lineEnd = CGRectGetMaxX(i.lastLine);
    CGFloat space = CGRectGetMaxX(bubble) - right - m.width - gap - lineEnd;
    CGFloat extra = MAX(0, -space);
    CGFloat leadingTolerance = MAX(3.0, MIN(6.0, i.lastLine.size.height * 0.25));
    BOOL lineAtBottom = i.lastLineKnown && fabs(CGRectGetMaxY(i.lastLine) - CGRectGetMaxY(i.content)) <= leadingTolerance;
    BOOL canWiden = i.outgoing ? CGRectGetMinX(bubble)-extra >= CGRectGetMinX(i.available)
                              : CGRectGetMaxX(bubble)+extra <= CGRectGetMaxX(i.available);
    r.inlineMetadata = lineAtBottom && canWiden;
    if (r.inlineMetadata) {
        if (i.outgoing) { bubble.origin.x -= extra; r.contentShiftX = -extra; }
        bubble.size.width += extra;
        CGFloat y = MAX(CGRectGetMinY(i.lastLine), CGRectGetMaxY(bubble)-bottom-m.height);
        metadata = CGRectMake(CGRectGetMaxX(bubble)-right-m.width, y, m.width, m.height);
        bubble.size.height = MAX(bubble.size.height, CGRectGetMaxY(metadata)+bottom-bubble.origin.y);
    } else {
        // Never clamp a footer back onto the last text line. Its full size
        // participates in the bubble envelope, including quotes and segments.
        CGFloat y = MAX(CGRectGetMaxY(i.content) + 2, CGRectGetMaxY(bubble)-bottom-m.height);
        metadata = CGRectMake(CGRectGetMaxX(bubble)-right-m.width, y, m.width, m.height);
        CGFloat minWidth = m.width + right + 11;
        if (bubble.size.width < minWidth) {
            CGFloat delta = minWidth-bubble.size.width;
            if (i.outgoing) { bubble.origin.x -= delta; r.contentShiftX = -delta; }
            bubble.size.width = minWidth;
            metadata.origin.x = CGRectGetMaxX(bubble)-right-m.width;
        }
        bubble.size.height = MAX(bubble.size.height, CGRectGetMaxY(metadata)+bottom-bubble.origin.y);
    }
    r.requiredHeight = MAX(0, CGRectGetMaxY(bubble)-CGRectGetMaxY(i.available));
    r.fits = CGRectContainsRect(i.available, bubble) && CGRectContainsRect(bubble, metadata);
    r.bubble=bubble; r.metadata=metadata; return r;
}

UIBezierPath *WXMessageOutline(CGRect rect, BOOL outgoing, BOOL previous, BOOL next) {
    // Construct one closed cubic outline at the actual destination size.
    // Tail tangents join the side and bottom curves; no overlapping triangles.
    CGFloat x=CGRectGetMinX(rect), y=CGRectGetMinY(rect), w=rect.size.width, h=rect.size.height;
    CGFloat radius=MIN(17, MIN(w,h)*0.5), small=MIN(5,radius), k=0.55228475;
    CGFloat tl=radius, tr=previous?small:radius, br=next?small:radius, bl=radius;
    UIBezierPath *p=[UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(x+tl,y)];
    [p addLineToPoint:CGPointMake(x+w-tr,y)];
    [p addCurveToPoint:CGPointMake(x+w,y+tr) controlPoint1:CGPointMake(x+w-tr+k*tr,y) controlPoint2:CGPointMake(x+w,y+tr-k*tr)];
    if (!next) {
        [p addLineToPoint:CGPointMake(x+w,MAX(y+tr,y+h-14))];
        [p addCurveToPoint:CGPointMake(x+w+6,y+h-1) controlPoint1:CGPointMake(x+w,y+h-7) controlPoint2:CGPointMake(x+w+2,y+h-3)];
        [p addCurveToPoint:CGPointMake(x+w-radius,y+h) controlPoint1:CGPointMake(x+w+1,y+h+1) controlPoint2:CGPointMake(x+w-radius*0.55,y+h)];
    } else {
        [p addLineToPoint:CGPointMake(x+w,y+h-br)];
        [p addCurveToPoint:CGPointMake(x+w-br,y+h) controlPoint1:CGPointMake(x+w,y+h-br+k*br) controlPoint2:CGPointMake(x+w-br+k*br,y+h)];
    }
    [p addLineToPoint:CGPointMake(x+bl,y+h)];
    [p addCurveToPoint:CGPointMake(x,y+h-bl) controlPoint1:CGPointMake(x+bl-k*bl,y+h) controlPoint2:CGPointMake(x,y+h-bl+k*bl)];
    [p addLineToPoint:CGPointMake(x,y+tl)];
    [p addCurveToPoint:CGPointMake(x+tl,y) controlPoint1:CGPointMake(x,y+tl-k*tl) controlPoint2:CGPointMake(x+tl-k*tl,y)];
    [p closePath];
    if (!outgoing) { [p applyTransform:CGAffineTransformMake(-1,0,0,1,CGRectGetMinX(rect)+CGRectGetMaxX(rect),0)]; }
    return p;
}
