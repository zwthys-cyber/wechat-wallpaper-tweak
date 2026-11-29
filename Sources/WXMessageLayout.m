#import "WXMessageLayout.h"
#import <math.h>
@implementation WXMessageLayoutInput @end
@implementation WXMessageLayoutResult @end

WXMessageLayoutResult *WXLayoutMessage(WXMessageLayoutInput *i) {
    WXMessageLayoutResult *r = [WXMessageLayoutResult new];
    if (CGRectIsEmpty(i.nativeBubble) || CGRectIsEmpty(i.available) || CGRectIsNull(i.content)) { return r; }
    CGFloat right = 9, bottom = 5, gap = 5;
    r.bubble = CGRectUnion(i.nativeBubble, CGRectInset(i.content, -11, -8));
    r.bubble.origin.x = MAX(CGRectGetMinX(i.available), r.bubble.origin.x);
    r.bubble.size.width = MIN(r.bubble.size.width, CGRectGetMaxX(i.available) - r.bubble.origin.x);
    CGSize m = i.metadataSize;
    if (m.width <= 0) { r.fits = CGRectContainsRect(i.available, r.bubble); return r; }
    if (i.overlayMedia) {
        r.bubble = i.nativeBubble;
        r.metadata = CGRectMake(CGRectGetMaxX(r.bubble)-right-m.width, CGRectGetMaxY(r.bubble)-bottom-m.height, m.width, m.height);
        r.fits = CGRectContainsRect(r.bubble, r.metadata); return r;
    }
    CGFloat lineEnd = CGRectGetMaxX(i.lastLine);
    CGFloat space = CGRectGetMaxX(r.bubble) - right - m.width - gap - lineEnd;
    CGFloat extra = MAX(0, -space);
    BOOL lineAtBottom = i.lastLineKnown && fabs(CGRectGetMaxY(i.lastLine) - CGRectGetMaxY(i.content)) < 3;
    BOOL canWiden = i.outgoing ? CGRectGetMinX(r.bubble)-extra >= CGRectGetMinX(i.available)
                              : CGRectGetMaxX(r.bubble)+extra <= CGRectGetMaxX(i.available);
    r.inlineMetadata = lineAtBottom && canWiden;
    if (r.inlineMetadata) {
        if (i.outgoing) { r.bubble.origin.x -= extra; r.contentShiftX = -extra; }
        r.bubble.size.width += extra;
        CGFloat y = CGRectGetMaxY(i.lastLine) - m.height;
        r.metadata = CGRectMake(CGRectGetMaxX(r.bubble)-right-m.width, y, m.width, m.height);
        r.bubble.size.height = MAX(r.bubble.size.height, CGRectGetMaxY(r.metadata)+bottom-r.bubble.origin.y);
    } else {
        // Never clamp a footer back onto the last text line. Its full size
        // participates in the bubble envelope, including quotes and segments.
        CGFloat y = CGRectGetMaxY(i.content) + 2;
        r.metadata = CGRectMake(CGRectGetMaxX(r.bubble)-right-m.width, y, m.width, m.height);
        CGFloat minWidth = m.width + right + 11;
        if (r.bubble.size.width < minWidth) {
            CGFloat delta = minWidth-r.bubble.size.width;
            if (i.outgoing) { r.bubble.origin.x -= delta; r.contentShiftX = -delta; }
            r.bubble.size.width = minWidth;
            r.metadata.origin.x = CGRectGetMaxX(r.bubble)-right-m.width;
        }
        r.bubble.size.height = MAX(r.bubble.size.height, CGRectGetMaxY(r.metadata)+bottom-r.bubble.origin.y);
    }
    r.requiredHeight = MAX(0, CGRectGetMaxY(r.bubble)-CGRectGetMaxY(i.available));
    r.fits = CGRectContainsRect(i.available, r.bubble) && CGRectContainsRect(r.bubble, r.metadata);
    return r;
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
        [p addLineToPoint:CGPointMake(x+w,y+h-14)];
        [p addCurveToPoint:CGPointMake(x+w+6,y+h-1) controlPoint1:CGPointMake(x+w,y+h-7) controlPoint2:CGPointMake(x+w+2,y+h-3)];
        [p addCurveToPoint:CGPointMake(x+w-8,y+h-3) controlPoint1:CGPointMake(x+w+2,y+h+1) controlPoint2:CGPointMake(x+w-4,y+h)];
        [p addCurveToPoint:CGPointMake(x+w-17,y+h) controlPoint1:CGPointMake(x+w-10,y+h-1) controlPoint2:CGPointMake(x+w-13,y+h)];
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
