#import "WXMessageRows.h"
#import "WXMessagePresentation.h"
#import "WXMessageLayout.h"
#import "WXMessageTheme.h"
#import "WXMessageBubbleHook.h"
#import "WXCommon.h"
#import "WXTelegramScene.h"
#import <math.h>
#import <string.h>

static const void *WXModelKey=&WXModelKey, *WXStateKey=&WXStateKey, *WXHostKey=&WXHostKey;
static const NSInteger WXLegacyTimeTag=0x57585454;
static id WXGet(id object, NSString *key) {
    if (!object) { return nil; }
    static NSMutableSet<NSString *> *unsupported;
    if (!unsupported) { unsupported=[NSMutableSet set]; }
    NSString *signature=[NSString stringWithFormat:@"%@.%@",NSStringFromClass([object class]),key];
    if ([unsupported containsObject:signature]) { return nil; }
    @try { return [object valueForKey:key]; } @catch (NSException *e) {
        if ([e.name isEqual:NSUndefinedKeyException]) { [unsupported addObject:signature]; }
        return nil;
    }
}
id WXMessageModelForCell(id cell) { return objc_getAssociatedObject(cell,WXModelKey) ?: WXGet(cell,@"viewModel"); }
void WXCaptureMessageModel(id cell,id model) { objc_setAssociatedObject(cell,WXModelKey,model,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
static UIView *WXRoot(id cell) { id v=WXGet(cell,@"cellView"); return [v isKindOfClass:UIView.class]?v:nil; }
@interface WXPresentationChange : NSObject
@property (nonatomic,weak) id view;
@property (nonatomic,copy) NSString *key;
@property (nonatomic,strong) id value;
@end
@implementation WXPresentationChange @end
static void WXSave(id cell,id view,NSString *key) {
    NSMutableArray *state=objc_getAssociatedObject(cell,WXStateKey);
    if (!state) { state=[NSMutableArray array]; objc_setAssociatedObject(cell,WXStateKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    for (WXPresentationChange *c in state) { if (c.view==view && [c.key isEqual:key]) { return; } }
    WXPresentationChange *c=[WXPresentationChange new]; c.view=view; c.key=key; id original=[view valueForKey:key];
    c.value=([key isEqual:@"attributedText"] ? [original copy] : original) ?: NSNull.null; [state addObject:c];
}
static void WXChange(id cell,id view,NSString *key,id value) {
    WXSave(cell,view,key);
    id old=[view valueForKey:key];
    if (old!=value && ![old isEqual:value]) { [view setValue:value forKey:key]; }
}
void WXRestoreMessagePresentation(id cell) {
    NSArray *state=objc_getAssociatedObject(cell,WXStateKey);
    for (WXPresentationChange *c in state.reverseObjectEnumerator) { [c.view setValue:c.value==NSNull.null?nil:c.value forKey:c.key]; }
    objc_setAssociatedObject(cell,WXStateKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // Remove all legacy timestamp instances, including those under fragments.
    UIView *root=WXRoot(cell); UIView *old;
    while ((old=[root viewWithTag:WXLegacyTimeTag])!=nil) { [old removeFromSuperview]; }
}

@interface WXMessageMetadataView : UIView
@property (nonatomic,strong) UILabel *timeLabel;
@property (nonatomic,strong) CAShapeLayer *statusLayer;
@property CGSize measuredSize;
- (void)configureTime:(NSString *)time status:(NSInteger)status color:(UIColor *)color font:(UIFont *)font media:(BOOL)media;
@end
@implementation WXMessageMetadataView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.userInteractionEnabled=NO; self.accessibilityElementsHidden=YES; self.opaque=NO;
        _timeLabel=[UILabel new]; [self addSubview:_timeLabel];
        _statusLayer=[CAShapeLayer layer]; [self.layer addSublayer:_statusLayer];
        _statusLayer.fillColor=UIColor.clearColor.CGColor; _statusLayer.lineCap=kCALineCapRound; _statusLayer.lineJoin=kCALineJoinRound;
    } return self;
}
- (void)configureTime:(NSString *)time status:(NSInteger)status color:(UIColor *)color font:(UIFont *)font media:(BOOL)media {
    self.timeLabel.text=time; self.timeLabel.font=font; self.timeLabel.textColor=color;
    CGSize text=[self.timeLabel sizeThatFits:CGSizeMake(200,50)];
    CGFloat pad=media?4:0, icon=status?14:0;
    self.measuredSize=CGSizeMake(ceil(text.width)+icon+pad*2,MAX(ceil(font.lineHeight),icon)+pad*2);
    self.timeLabel.frame=CGRectMake(pad,pad,ceil(text.width),ceil(font.lineHeight));
    CGFloat x=ceil(text.width)+pad+3, y=pad+2;
    UIBezierPath *path=[UIBezierPath bezierPath];
    if (status==1) { // Clock: native view model explicitly says sending.
        [path appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(x,y,10,10)]];
        [path moveToPoint:CGPointMake(x+5,y+2)]; [path addLineToPoint:CGPointMake(x+5,y+5)]; [path addLineToPoint:CGPointMake(x+8,y+5)];
    } else if (status==2) { // One vector check, never a fabricated read receipt.
        [path moveToPoint:CGPointMake(x,y+5)]; [path addLineToPoint:CGPointMake(x+3,y+8)]; [path addLineToPoint:CGPointMake(x+10,y+1)];
    } else if (status==3) {
        [path appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(x,y,10,10)]];
        [path moveToPoint:CGPointMake(x+5,y+2)]; [path addLineToPoint:CGPointMake(x+5,y+5.5)];
        [path moveToPoint:CGPointMake(x+5,y+7.5)]; [path addLineToPoint:CGPointMake(x+5,y+8)];
    }
    self.statusLayer.path=path.CGPath; self.statusLayer.lineWidth=1.2;
    self.statusLayer.strokeColor=(status==3?UIColor.systemRedColor:color).CGColor;
    self.backgroundColor=media?[UIColor colorWithWhite:0 alpha:0.48]:UIColor.clearColor;
    self.layer.cornerRadius=media?7:0;
}
@end

@interface WXMessageEntity : NSObject
@property (nonatomic,strong) NSMutableArray<UITableViewCell *> *cells;
@property (nonatomic,strong) NSMutableArray<UIView *> *roots;
@property (nonatomic,strong) NSMutableArray<UIView *> *richViews;
@property (nonatomic,strong) NSMutableArray<UIView *> *backgrounds;
@property (nonatomic,strong) NSMutableArray<UIView *> *bodies;
@property (nonatomic,copy) NSString *identity;
@property (nonatomic,copy) NSString *peer;
@property (nonatomic,copy) NSString *senderID;
@property (nonatomic,strong) id model;
@property CGRect bubble;
@property CGRect content;
@property CGRect lastLine;
@property CGRect available;
@property BOOL lastKnown;
@property BOOL outgoing;
@property BOOL media;
@property BOOL text;
@property NSTimeInterval timestamp;
@property NSInteger firstRow;
@property NSInteger lastRow;
@property NSInteger section;
@property BOOL compact;
@property BOOL finalFragment;
@property (nonatomic,strong) NSMutableArray<NSDictionary *> *measurements;
@end
@implementation WXMessageEntity
- (instancetype)init { if ((self=[super init])) { _cells=[NSMutableArray array]; _roots=[NSMutableArray array]; _richViews=[NSMutableArray array]; _backgrounds=[NSMutableArray array]; _bodies=[NSMutableArray array]; _bubble=CGRectNull; _content=CGRectNull; _compact=NO; _finalFragment=YES; _measurements=[NSMutableArray array]; } return self; }
@end
@interface WXMessageCanvas : UIView
@property (nonatomic,weak) UIView *owner;
@end
@interface WXMessageHost : NSObject
@property (nonatomic,weak) UIView *host;
@property (nonatomic,strong) WXMessageCanvas *background;
@property (nonatomic,strong) WXMessageCanvas *metadata;
@property (nonatomic,strong) NSHashTable *cells;
@property BOOL scheduled;
@property BOOL rendering;
@property NSUInteger renderCount;
@end
@implementation WXMessageHost @end
@implementation WXMessageCanvas
- (instancetype)initWithFrame:(CGRect)frame { if ((self=[super initWithFrame:frame])) { self.userInteractionEnabled=NO; self.accessibilityElementsHidden=YES; self.backgroundColor=UIColor.clearColor; self.opaque=NO; } return self; }
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previous]) { WXInvalidateMessagePresentations(); }
}
@end
static NSHashTable<WXMessageHost *> *WXHosts(void) { static NSHashTable *hosts; static dispatch_once_t once; dispatch_once(&once,^{ hosts=[NSHashTable weakObjectsHashTable]; }); return hosts; }
static WXMessageHost *WXHost(UIView *host) {
    WXMessageHost *state=objc_getAssociatedObject(host,WXHostKey);
    if (!state) {
        state=[WXMessageHost new]; state.host=host; state.cells=[NSHashTable weakObjectsHashTable];
        state.background=[WXMessageCanvas new]; state.metadata=[WXMessageCanvas new]; state.background.owner=host; state.metadata.owner=host;
        [host insertSubview:state.background atIndex:0]; [host addSubview:state.metadata];
        objc_setAssociatedObject(host,WXHostKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC); [WXHosts() addObject:state];
    } return state;
}
static BOOL WXVisible(UIView *view) { return !view.hidden && view.alpha>0.01 && !CGRectIsEmpty(view.bounds); }
static BOOL WXClass(UIView *view,NSString *name) { Class c=NSClassFromString(name); return c && [view isKindOfClass:c]; }
static void WXCollectContent(UIView *view,NSMutableArray *rich,NSMutableArray *backgrounds,NSUInteger depth) {
    if (depth>16 || !WXVisible(view) || WXClass(view,@"MMHeadImageView")) { return; }
    if (WXClass(view,@"RichTextView")) { [rich addObject:view]; return; }
    for (UIView *child in view.subviews) {
        // Only sibling decorations of a native rich view qualify as a text
        // background. Emoji images, avatars, link previews and media survive.
        if (WXClass(child,@"YYAsyncImageView") && WXVisible(child) && child.bounds.size.width>=view.bounds.size.width*0.8 && child.bounds.size.height>=20) {
            BOOL siblingRich=NO;
            for (UIView *sibling in view.subviews) { if (WXClass(sibling,@"RichTextView")) { siblingRich=YES; break; } }
            if (siblingRich && ![backgrounds containsObject:child]) { [backgrounds addObject:child]; }
        }
        WXCollectContent(child,rich,backgrounds,depth+1);
    }
}
static void WXCollectAncillaryLabels(UIView *view,NSMutableArray *labels) {
    if (!WXVisible(view) || WXClass(view,@"RichTextView")) { return; }
    if ([view isKindOfClass:UILabel.class] && ![labels containsObject:view]) { [labels addObject:view]; }
    for (UIView *child in view.subviews) { WXCollectAncillaryLabels(child,labels); }
}
static UIView *WXLargestMedia(UIView *view,UIView *best) {
    if (!WXVisible(view) || WXClass(view,@"MMHeadImageView")) { return best; }
    if ([view isKindOfClass:UIImageView.class] && view.bounds.size.width>=60 && view.bounds.size.height>=50 &&
        view.bounds.size.width*view.bounds.size.height>best.bounds.size.width*best.bounds.size.height) { best=view; }
    for (UIView *child in view.subviews) { best=WXLargestMedia(child,best); }
    return best;
}
static CGRect WXInteractionBounds(UIView *view,NSArray *backgrounds,UIView *host) {
    if (!WXVisible(view) || [backgrounds containsObject:view] || WXClass(view,@"RichTextView")) { return CGRectNull; }
    CGRect result=CGRectNull;
    BOOL visibleControl=[view isKindOfClass:UIControl.class];
    if ([view isKindOfClass:UIButton.class]) {
        UIButton *button=(id)view; visibleControl=button.currentImage!=nil || button.currentTitle.length>0;
    }
    if (visibleControl || [view isKindOfClass:UIImageView.class]) { result=[view convertRect:view.bounds toView:host]; }
    for (UIView *child in view.subviews) { result=CGRectUnion(result,WXInteractionBounds(child,backgrounds,host)); }
    return result;
}
static NSTimeInterval WXTime(id message) {
    NSNumber *value=WXGet(message,@"m_uiCreateTime") ?: WXGet(message,@"m_uiSendTime");
    double t=[value respondsToSelector:@selector(doubleValue)]?[value doubleValue]:0;
    return t>1e11?t/1000:t;
}
static NSString *WXIdentity(id message) {
    NSString *from=WXGet(message,@"m_nsFromUsr"), *to=WXGet(message,@"m_nsToUsr");
    if (![from isKindOfClass:NSString.class] || ![to isKindOfClass:NSString.class]) { return [NSString stringWithFormat:@"pointer:%p",message]; }
    // Message IDs are scoped to the conversation, never time or text equality.
    for (NSString *key in @[@"m_n64MesSvrID",@"m_uiMesLocalID"]) {
        id number=WXGet(message,key);
        if ([number respondsToSelector:@selector(unsignedLongLongValue)] && [number unsignedLongLongValue]>0) {
            return [NSString stringWithFormat:@"%@|%@|%@|%@",from,to,key,number];
        }
    }
    return [NSString stringWithFormat:@"pointer:%p",message];
}
NSString *WXMessageIdentityForModel(id model) {
    id message=WXGet(model,@"messageWrap"); return message?WXIdentity(message):nil;
}
static NSArray<UIView *> *WXNativeContainers(UIView *root,UIView *body,NSArray *rich) {
    NSMutableArray *containers=[NSMutableArray arrayWithObject:body], *result=[NSMutableArray array];
    [containers addObjectsFromArray:rich];
    for (UIView *candidate in containers) {
        UIView *top=candidate;
        while (top.superview && top.superview!=root) { top=top.superview; }
        if (top.superview==root && ![result containsObject:top]) { [result addObject:top]; }
    }
    return result;
}
@protocol WXNativeRichMetrics <NSObject>
- (CGRect)frameOfLastLine;
@end
static CGRect WXNativeLastLine(UIView *rich,UIView *host,BOOL *known) {
    SEL selector=NSSelectorFromString(@"frameOfLastLine");
    Method method=class_getInstanceMethod(rich.class,selector);
    char type[128]={0};
    if (method) { method_getReturnType(method,type,sizeof(type)); }
    if (method && method_getNumberOfArguments(method)==2 && strcmp(type,@encode(CGRect))==0) {
        CGRect line=[(id<WXNativeRichMetrics>)rich frameOfLastLine];
        if (isfinite(line.origin.x) && isfinite(line.origin.y) && !CGRectIsEmpty(line) && CGRectContainsRect(CGRectInset(rich.bounds,-1,-1),line)) {
            *known=YES; return [rich convertRect:line toView:host];
        }
    }
    // Exact native last-line metrics are required for inline placement. Rich
    // views with opaque internal layout get a dedicated footer instead.
    *known=NO; return [rich convertRect:rich.bounds toView:host];
}
static void WXThemeRich(id cell,UIView *rich,WXMessageTheme *theme) {
    if (![rich isKindOfClass:UILabel.class]) { return; }
    UILabel *label=(id)rich;
    NSAttributedString *original=label.attributedText;
    // UILabel may rewrite attributed colors when textColor changes. Snapshot
    // its complete original runs first and restore those last.
    WXSave(cell,label,@"attributedText");
    WXChange(cell,label,@"textColor",theme.text);
    WXChange(cell,label,@"tintColor",theme.link);
    if (original.length) {
        NSMutableAttributedString *styled=[original mutableCopy];
        [original enumerateAttributesInRange:NSMakeRange(0,original.length) options:0 usingBlock:^(NSDictionary *attrs,NSRange range,BOOL *stop) {
            // Explicit link ranges stay links; only their theme color changes.
            BOOL link=attrs[NSLinkAttributeName]!=nil;
            UIColor *old=attrs[NSForegroundColorAttributeName];
            CGFloat red=0,green=0,blue=0,alpha=0;
            if (!link && [old isKindOfClass:UIColor.class] && [old getRed:&red green:&green blue:&blue alpha:&alpha]) { link=blue>red+0.12 && blue>green+0.05; }
            [styled addAttribute:NSForegroundColorAttributeName value:link?theme.link:theme.text range:range];
        }];
        WXChange(cell,label,@"attributedText",styled);
    }
    [label setNeedsDisplay];
}
static NSString *WXClock(NSTimeInterval time) {
    static NSDateFormatter *f; static dispatch_once_t once;
    dispatch_once(&once,^{ f=[NSDateFormatter new]; f.dateFormat=@"HH:mm"; f.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]; });
    f.timeZone=NSTimeZone.localTimeZone;
    return [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:time]];
}
static NSInteger WXStatus(WXMessageEntity *entity) {
    if (!entity.outgoing) { return 0; }
    id model=entity.model;
    if ([WXGet(model,@"isShowSendFailView") boolValue]) { return 3; }
    if ([WXGet(model,@"isShowSendingView") boolValue]) { return 1; }
    // Absence of a pending flag is not proof of successful transmission.
    // Only an explicit native success flag earns a tick.
    if ([WXGet(model,@"isSendSuccess") boolValue] || [WXGet(model,@"isShowSendSuccessView") boolValue]) { return 2; }
    return 0;
}

static UIView *WXFirstNativeRich(UIView *view) {
    if (WXClass(view,@"RichTextView")) { return view; }
    for (UIView *child in view.subviews) { UIView *rich=WXFirstNativeRich(child); if (rich) { return rich; } }
    return nil;
}
static void WXAlignNativeFragments(WXMessageEntity *entity,UIView *host) {
    if (!entity.text || entity.cells.count<2) { return; }
    NSMutableArray *anchors=[NSMutableArray array];
    CGFloat left=CGFLOAT_MAX,right=-CGFLOAT_MAX; BOOL rtl=NO;
    for (UITableViewCell *cell in entity.cells) {
        UIView *root=WXRoot(cell), *bg=WXGet(root,@"getBgImageView");
        UIView *rich=WXFirstNativeRich(bg.superview);
        if (!rich) { continue; }
        CGRect rect=[rich convertRect:rich.bounds toView:host];
        if (!anchors.count) {
            rtl=rich.effectiveUserInterfaceLayoutDirection==UIUserInterfaceLayoutDirectionRightToLeft;
            if ([rich isKindOfClass:UILabel.class] && ((UILabel *)rich).textAlignment==NSTextAlignmentRight) { rtl=YES; }
        }
        left=MIN(left,CGRectGetMinX(rect)); right=MAX(right,CGRectGetMaxX(rect));
        [anchors addObject:@{@"cell":cell,@"rich":rich}];
    }
    for (NSDictionary *entry in anchors) {
        UITableViewCell *cell=entry[@"cell"]; UIView *root=WXRoot(cell), *rich=entry[@"rich"];
        CGRect rect=[rich convertRect:rich.bounds toView:host];
        CGFloat shift=rtl?right-CGRectGetMaxX(rect):left-CGRectGetMinX(rect);
        if (fabs(shift)<0.5) { continue; }
        BOOL safe=YES;
        for (UIView *view in entity.richViews) {
            if (![view isDescendantOfView:root]) { continue; }
            CGRect target=CGRectOffset([view convertRect:view.bounds toView:cell],shift,0);
            if (CGRectGetMinX(target)<0 || CGRectGetMaxX(target)>cell.bounds.size.width) { safe=NO; break; }
        }
        if (!safe) { continue; }
        // A continuation's native bubble may be much narrower than the first
        // fragment. Normalize the paragraph column without changing any rich
        // view width, content, link ranges or its owning cell.
        for (UIView *container in entity.bodies) {
            if ([container isDescendantOfView:root]) { CGRect frame=container.frame; frame.origin.x+=shift; WXChange(cell,container,@"frame",[NSValue valueWithCGRect:frame]); }
        }
        for (NSUInteger n=0;n<entity.measurements.count;n++) {
            NSDictionary *old=entity.measurements[n]; if (old[@"cell"]!=cell) { continue; }
            NSMutableDictionary *measurement=[old mutableCopy];
            measurement[@"content"]=[NSValue valueWithCGRect:CGRectOffset([old[@"content"] CGRectValue],shift,0)];
            measurement[@"last"]=[NSValue valueWithCGRect:CGRectOffset([old[@"last"] CGRectValue],shift,0)];
            entity.measurements[n]=measurement;
        }
        if (entity.cells.lastObject==cell) { entity.lastLine=CGRectOffset(entity.lastLine,shift,0); }
    }
    CGRect horizontal=CGRectNull;
    for (UIView *rich in entity.richViews) { horizontal=CGRectUnion(horizontal,[rich convertRect:rich.bounds toView:host]); }
    if (!CGRectIsNull(horizontal)) { CGRect content=entity.content; content.origin.x=horizontal.origin.x; content.size.width=horizontal.size.width; entity.content=content; }
}

void WXRenderMessageCells(NSArray<UITableViewCell *> *cells,UIView *host) {
    WXMessageHost *state=WXHost(host);
    if (state.rendering) { return; }
    state.rendering=YES; state.renderCount++;
    @try {
        for (UITableViewCell *old in state.cells.allObjects) { WXRestoreMessagePresentation(old); }
        [state.cells removeAllObjects];
        for (UITableViewCell *cell in cells) { WXRestoreMessagePresentation(cell); [state.cells addObject:cell]; }
        for (UIView *view in state.background.subviews.copy) { [view removeFromSuperview]; }
        for (UIView *view in state.metadata.subviews.copy) { [view removeFromSuperview]; }
        CGSize size=[host isKindOfClass:UIScrollView.class]?((UIScrollView *)host).contentSize:host.bounds.size;
        CGRect canvas=CGRectMake(0,0,host.bounds.size.width,MAX(size.height,host.bounds.size.height));
        if (!CGRectEqualToRect(state.background.frame,canvas)) { state.background.frame=canvas; }
        if (!CGRectEqualToRect(state.metadata.frame,canvas)) { state.metadata.frame=canvas; }
        state.background.hidden=NO; state.metadata.hidden=NO;
        UIView *nativeBackground=[host isKindOfClass:UITableView.class]?((UITableView *)host).backgroundView:nil;
        if (nativeBackground.superview==host) {
            NSUInteger backgroundIndex=[host.subviews indexOfObjectIdenticalTo:nativeBackground], canvasIndex=[host.subviews indexOfObjectIdenticalTo:state.background];
            if (canvasIndex<=backgroundIndex) { [host insertSubview:state.background aboveSubview:nativeBackground]; }
        } else if (host.subviews.firstObject!=state.background) { [host sendSubviewToBack:state.background]; }
        if (host.subviews.lastObject!=state.metadata) { [host bringSubviewToFront:state.metadata]; }
        if ([host isKindOfClass:UITableView.class] && ((UITableView *)host).editing) { WXResetMessageRows((id)host); return; }
        if (!WXMessageBubbleRoundedBubblesEnabled() && [host isKindOfClass:UITableView.class]) { WXResetMessageRows((id)host); }
        if (!WXMessageBubbleRoundedBubblesEnabled() && !WXMessageBubbleInfoEnabled()) { return; }
        NSArray *sorted=[cells sortedArrayUsingComparator:^NSComparisonResult(UITableViewCell *a,UITableViewCell *b) {
            CGFloat ay=CGRectGetMinY([a convertRect:a.bounds toView:host]), by=CGRectGetMinY([b convertRect:b.bounds toView:host]);
            return [@(ay) compare:@(by)];
        }];
        NSMutableArray<WXMessageEntity *> *entities=[NSMutableArray array];
        UITableView *table=[host isKindOfClass:UITableView.class]?(id)host:nil;
        BOOL bound=table && WXBindMessageRows(table,sorted);
        NSUInteger ordinal=0;
        for (UITableViewCell *cell in sorted) {
            UIView *root=WXRoot(cell); id model=WXMessageModelForCell(cell); id message=WXGet(model,@"messageWrap");
            if (!root || !message || !WXVisible(root)) { ordinal++; continue; }
            NSString *name=NSStringFromClass(root.class);
            BOOL text=WXClass(root,@"TextMessageCellView");
            BOOL media=[name containsString:@"ImageMessage"] || [name containsString:@"VideoMessage"];
            BOOL voice=[name containsString:@"VoiceMessage"] || [name containsString:@"AudioMessage"];
            // Opaque card containers preserve native rendering and interaction.
            if (!text && !media && !voice) { ordinal++; continue; }
            UIView *bg=WXGet(root,@"getBgImageView");
            if (![bg isKindOfClass:UIView.class] || ![bg isDescendantOfView:root]) { bg=nil; }
            UIView *body=bg.superview;
            if (media) { body=WXLargestMedia(root,nil); }
            if (!body || body==root || !WXVisible(body)) { ordinal++; continue; }
            NSIndexPath *index=table?[table indexPathForCell:cell]:nil;
            CGRect cellRect=[cell convertRect:cell.bounds toView:host];
            NSMutableArray<UIView *> *rich=[NSMutableArray array], *backgrounds=[NSMutableArray array];
            if (text || voice) { WXCollectContent(root,rich,backgrounds,0); WXCollectAncillaryLabels(body,rich); }
            if (bg && !media && ![backgrounds containsObject:bg]) { [backgrounds addObject:bg]; }
            BOOL rowApplied=NO;
            CGFloat rowShift=bound && index?WXAppliedMessageRowShift(table,index,model,cell.bounds.size.height,&rowApplied):0;
            NSArray *containers=WXNativeContainers(root,body,rich);
            if (rowApplied && rowShift) {
                for (UIView *container in containers) { CGRect frame=container.frame; frame.origin.y+=rowShift; WXChange(cell,container,@"frame",[NSValue valueWithCGRect:frame]); }
            }
            CGRect envelope=[body convertRect:body.bounds toView:host];
            CGRect content=CGRectNull, last=CGRectZero; BOOL known=NO;
            for (UIView *view in rich) {
                CGRect box=[view convertRect:view.bounds toView:host];
                content=CGRectUnion(content,box);
                BOOL measured=NO; CGRect line=WXNativeLastLine(view,host,&measured);
                if (CGRectIsEmpty(last) || CGRectGetMaxY(box)>CGRectGetMaxY(last)+0.5 || (fabs(CGRectGetMaxY(box)-CGRectGetMaxY(last))<0.5 && CGRectGetMaxX(line)>CGRectGetMaxX(last))) { last=line; known=measured; }
            }
            if (voice || text) {
                CGRect controls=WXInteractionBounds(body,backgrounds,host);
                if (!CGRectIsNull(controls)) {
                    if (CGRectIsNull(content) || CGRectGetMaxY(controls)>CGRectGetMaxY(content)) { known=NO; }
                    content=CGRectUnion(content,controls);
                }
                if (voice) { known=NO; }
            }
            // Quote containers are part of the same entity envelope, even
            // though WeChat installs them as siblings of the text body.
            for (UIView *view in root.subviews) {
                if (WXClass(view,@"MMInputMsgReferView") && WXVisible(view)) {
                    known=NO; CGRect quote=[view convertRect:view.bounds toView:host]; envelope=CGRectUnion(envelope,quote);
                    if (!CGRectIsNull(content)) { content.size.height=MAX(CGRectGetMaxY(content),CGRectGetMaxY(quote))-content.origin.y; }
                }
            }
            if (CGRectIsNull(content)) {
                if (media) { content=envelope; }
                else { content=CGRectInset(envelope,11,8); known=NO; }
            }
            NSInteger row=index?index.row:(NSInteger)ordinal, section=index?index.section:0; ordinal++;
            CGRect available=CGRectMake(8,cellRect.origin.y,MAX(0,host.bounds.size.width-16),cellRect.size.height);
            NSString *identity=WXIdentity(message);
            WXMessageEntity *entity=entities.lastObject;
            if (!entity || ![entity.identity isEqual:identity] || entity.lastRow+1!=row || entity.section!=section || entity.media!=media) {
                entity=[WXMessageEntity new]; entity.identity=identity; entity.firstRow=row; entity.section=section; entity.model=model;
                entity.outgoing=[WXGet(model,@"isSender") boolValue]; entity.media=media; entity.text=text; entity.timestamp=WXTime(message);
                NSString *from=WXGet(message,@"m_nsFromUsr"), *to=WXGet(message,@"m_nsToUsr");
                entity.senderID=[from isKindOfClass:NSString.class]?from:@"";
                entity.peer=[NSString stringWithFormat:@"%@|%@",from ?: @"",to ?: @""];
                entity.available=available; [entities addObject:entity];
            }
            entity.lastRow=row; [entity.cells addObject:cell]; [entity.roots addObject:root];
            [entity.richViews addObjectsFromArray:rich]; [entity.backgrounds addObjectsFromArray:backgrounds];
            for (UIView *container in containers) { if (![entity.bodies containsObject:container]) { [entity.bodies addObject:container]; } }
            entity.compact=entity.compact || rowApplied;
            entity.finalFragment=!(bound && index && WXRowContinuesMessage(table,index,model,1));
            if (index) {
                CGRect local=CGRectOffset(content,-cellRect.origin.x,-cellRect.origin.y-rowShift);
                CGRect localLine=CGRectOffset(last,-cellRect.origin.x,-cellRect.origin.y-rowShift);
                [entity.measurements addObject:@{@"cell":cell,@"index":index,@"model":model,@"content":[NSValue valueWithCGRect:local],@"last":[NSValue valueWithCGRect:localLine],@"known":@(known)}];
            }
            entity.bubble=CGRectUnion(entity.bubble,envelope); entity.content=CGRectUnion(entity.content,content);
            entity.available=CGRectUnion(entity.available,available);
            if (CGRectIsEmpty(entity.lastLine) || CGRectGetMaxY(last)>=CGRectGetMaxY(entity.lastLine)) { entity.lastLine=last; entity.lastKnown=known; }
        }
        for (NSUInteger n=0;n<entities.count;n++) {
            WXMessageEntity *e=entities[n];
            WXAlignNativeFragments(e,host);
            UIView *root=e.roots.firstObject;
            WXMessageTheme *theme=[WXMessageTheme themeForOutgoing:e.outgoing traits:root.traitCollection];
            WXMessageMetadataView *metadata=[WXMessageMetadataView new];
            UIFont *font=[UIFont systemFontOfSize:11 weight:UIFontWeightRegular];
            BOOL info=WXMessageBubbleInfoEnabled() && e.timestamp>0 && e.finalFragment;
            if (info) { [metadata configureTime:WXClock(e.timestamp) status:WXStatus(e) color:e.media?UIColor.whiteColor:theme.metadata font:font media:e.media]; }
            // Propose native row metrics only after proving the source array
            // maps these exact model objects to these exact index paths.
            // This removes per-fragment padding without moving hit targets
            // outside their original cells or rewriting the native text.
            NSString *from=WXGet(WXGet(e.model,@"messageWrap"),@"m_nsFromUsr"), *to=WXGet(WXGet(e.model,@"messageWrap"),@"m_nsToUsr");
            BOOL personal=[from isKindOfClass:NSString.class] && [to isKindOfClass:NSString.class] && from.length && to.length && ![from hasSuffix:@"@chatroom"] && ![to hasSuffix:@"@chatroom"];
            if (bound && e.text && personal && WXMessageBubbleRoundedBubblesEnabled()) {
                for (NSDictionary *measurement in e.measurements) {
                    NSIndexPath *index=measurement[@"index"]; id model=measurement[@"model"];
                    CGRect native=[measurement[@"content"] CGRectValue], line=[measurement[@"last"] CGRectValue];
                    BOOL continuation=WXRowContinuesMessage(table,index,model,-1), more=WXRowContinuesMessage(table,index,model,1);
                    CGFloat top=continuation?0:8, shift=top-native.origin.y, height=top+native.size.height+2;
                    if (!more) {
                        WXMessageLayoutInput *plan=[WXMessageLayoutInput new];
                        plan.content=CGRectOffset(native,0,shift); plan.lastLine=CGRectOffset(line,0,shift); plan.lastLineKnown=[measurement[@"known"] boolValue];
                        plan.nativeBubble=CGRectMake(e.bubble.origin.x,0,e.bubble.size.width,CGRectGetMaxY(plan.content)+8);
                        plan.available=CGRectMake(8,0,host.bounds.size.width-16,100000); plan.outgoing=e.outgoing;
                        plan.metadataSize=WXMessageBubbleInfoEnabled()?metadata.measuredSize:CGSizeZero;
                        WXMessageLayoutResult *result=WXLayoutMessage(plan);
                        if (!result.fits) { continue; }
                        height=CGRectGetMaxY(result.bubble)+(WXRowJoinsNextMessage(table,index,model)?3:9);
                    }
                    WXProposeMessageRow(table,index,model,height,shift);
                }
            }
            CGRect envelope=e.bubble;
            if (e.compact) {
                envelope.origin.y=e.content.origin.y-8; envelope.size.height=e.content.size.height+16;
                // A continuation may begin at the viewport boundary; its
                // joined top belongs to the preceding row of the same entity.
                if (bound && e.measurements.count) {
                    NSIndexPath *first=e.measurements.firstObject[@"index"]; id model=e.measurements.firstObject[@"model"];
                    NSInteger row=first.row;
                    while (row>0 && WXRowContinuesMessage(table,[NSIndexPath indexPathForRow:row inSection:first.section],model,-1)) { row--; break; }
                    if (row<first.row) { CGRect preceding=[table rectForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:first.section]]; e.available=CGRectUnion(e.available,preceding); }
                }
            }
            WXMessageLayoutInput *input=[WXMessageLayoutInput new]; input.nativeBubble=envelope; input.content=e.content;
            input.lastLine=e.lastLine; input.lastLineKnown=e.lastKnown; input.available=e.available;
            input.outgoing=e.outgoing; input.overlayMedia=e.media; input.metadataSize=info?metadata.measuredSize:CGSizeZero;
            WXMessageLayoutResult *layout=WXLayoutMessage(input);
            if (!layout.fits) {
                // Failing closed preserves all native content. Never hide a
                // background or squeeze metadata over text to fake a pass.
                static NSUInteger skipped=0;
                if (skipped++<12) { WXLog(@"消息布局保留原生: class=%@ fragments=%lu requiredExtraHeight=%.1f lastLineKnown=%d",NSStringFromClass(root.class),(unsigned long)e.cells.count,layout.requiredHeight,e.lastKnown); }
                for (NSDictionary *measurement in e.measurements) {
                    UITableViewCell *cell=measurement[@"cell"]; WXRestoreMessagePresentation(cell);
                    if (e.compact) { WXRejectMessageRow(table,measurement[@"index"],measurement[@"model"]); }
                }
                continue;
            }
            BOOL custom=WXMessageBubbleRoundedBubblesEnabled() && !e.media;
            if (!custom && !e.media) {
                // A native background cannot contain a larger custom footer.
                // Turning off the custom outline also turns off its metadata.
                continue;
            }
            for (UITableViewCell *cell in e.cells) {
                UIView *r=WXRoot(cell);
                WXChange(cell,cell,@"backgroundColor",UIColor.clearColor);
                WXChange(cell,cell.contentView,@"backgroundColor",UIColor.clearColor);
                WXChange(cell,r,@"backgroundColor",UIColor.clearColor);
                for (UIView *bg in e.backgrounds) { if ([bg isDescendantOfView:r]) { WXChange(cell,bg,@"alpha",@0); } }
                if (custom) {
                    for (UIView *rich in e.richViews) { if ([rich isDescendantOfView:r]) {
                        WXThemeRich(cell,rich,theme);
                        for (UIView *parent=rich.superview;parent && parent!=r;parent=parent.superview) {
                            if (WXClass(parent,@"MMInputMsgReferView")) { break; }
                            if (parent.class==UIView.class) { WXChange(cell,parent,@"backgroundColor",UIColor.clearColor); }
                        }
                    } }
                    // Move each native body only as a whole. No width/height
                    // changes, fragment rewriting or replacement text views.
                    for (UIView *body in e.bodies) {
                        if ([body isDescendantOfView:r]) {
                            if (!WXClass(body,@"MMInputMsgReferView")) { WXChange(cell,body,@"backgroundColor",UIColor.clearColor); }
                            if (layout.contentShiftX) { CGRect f=body.frame; f.origin.x+=layout.contentShiftX; WXChange(cell,body,@"frame",[NSValue valueWithCGRect:f]); }
                        }
                    }
                }
            }
            if (custom) {
                BOOL previous=NO,next=NO;
                WXMessageEntity *p=n?entities[n-1]:nil, *q=n+1<entities.count?entities[n+1]:nil;
                if (p) { previous=p.section==e.section && p.lastRow+1==e.firstRow && [p.peer isEqual:e.peer] && [p.senderID isEqual:e.senderID] && p.outgoing==e.outgoing && p.timestamp>0 && e.timestamp>=p.timestamp && e.timestamp-p.timestamp<=300; }
                if (q) { next=q.section==e.section && e.lastRow+1==q.firstRow && [q.peer isEqual:e.peer] && [q.senderID isEqual:e.senderID] && q.outgoing==e.outgoing && e.timestamp>0 && q.timestamp>=e.timestamp && q.timestamp-e.timestamp<=300; }
                UIView *surface=[UIView new]; surface.userInteractionEnabled=NO; surface.opaque=NO; surface.backgroundColor=UIColor.clearColor; surface.frame=CGRectInset(layout.bubble,-7,-1);
                surface.accessibilityIdentifier=@"wx.message.background";
                CAShapeLayer *shape=[CAShapeLayer layer];
                // Surface is not attached yet; convert by its known origin.
                CGRect body=CGRectOffset(layout.bubble,-surface.frame.origin.x,-surface.frame.origin.y);
                shape.path=WXMessageOutline(body,e.outgoing,previous,next).CGPath; shape.fillColor=theme.fill.CGColor;
                [surface.layer addSublayer:shape]; [state.background addSubview:surface];
            }
            if (info) { metadata.frame=layout.metadata; metadata.accessibilityIdentifier=@"wx.message.metadata"; [state.metadata addSubview:metadata]; }
            static NSUInteger logged=0;
            if (logged++<16) {
                NSString *identityKind=[e.identity containsString:@"m_n64MesSvrID"]?@"server":([e.identity containsString:@"m_uiMesLocalID"]?@"local":@"wrap-pointer");
                WXLog(@"统一消息布局: type=%@ model=%@ identity=%@ fragments=%lu richViews=%lu inline=%d bubble=%@ metadata=%@ status=%ld",NSStringFromClass(root.class),NSStringFromClass([e.model class]),identityKind,(unsigned long)e.cells.count,(unsigned long)e.richViews.count,layout.inlineMetadata,WXGeometryDescription(layout.bubble),WXGeometryDescription(layout.metadata),(long)WXStatus(e));
            }
        }
        if (bound) { WXCommitMessageRows(table); }
    } @finally { state.rendering=NO; }
}
static void WXScheduleHost(WXMessageHost *state) {
    if (state.scheduled || !state.host) { return; } state.scheduled=YES;
    dispatch_async(dispatch_get_main_queue(),^{
        UIView *host=state.host;
        if (!host) { state.scheduled=NO; return; }
        @try {
            // Keep scheduled set during native layout to coalesce its nested
            // callbacks rather than creating a second render for each child.
            [host layoutIfNeeded];
            NSArray *cells=[host isKindOfClass:UITableView.class]?((UITableView *)host).visibleCells:state.cells.allObjects;
            WXRenderMessageCells(cells,host);
        } @catch (NSException *e) {
            for (UITableViewCell *cell in state.cells.allObjects) { WXRestoreMessagePresentation(cell); }
            state.background.hidden=YES; state.metadata.hidden=YES; WXLogException(e,@"unified message presentation");
        } @finally { state.scheduled=NO; }
    });
}
void WXScheduleMessagePresentation(id cell) {
    UIView *view=(UIView *)cell;
    for (UIView *parent=view.superview;parent;parent=parent.superview) {
        if ([parent isKindOfClass:UITableView.class]) { WXMessageHost *state=WXHost(parent); [state.cells addObject:cell]; WXScheduleHost(state); return; }
    }
}
void WXInvalidateMessagePresentations(void) {
    for (WXMessageHost *host in WXHosts().allObjects) {
        for (UITableViewCell *cell in host.cells.allObjects) { [cell setNeedsLayout]; }
        WXScheduleHost(host);
    }
}
void WXInstallMessagePresentationHooks(void) {
    static BOOL installed=NO; if (installed) { return; } installed=YES;
    Class cls=UITableView.class; SEL selector=@selector(layoutSubviews);
    void (*original)(id,SEL)=(void *)method_getImplementation(class_getInstanceMethod(cls,selector));
    IMP replacement=imp_implementationWithBlock(^(UITableView *table) { original(table,selector); WXMessageHost *state=objc_getAssociatedObject(table,WXHostKey); if (state && !state.rendering) { WXScheduleHost(state); } });
    WXSwizzleInstanceMethod(cls,selector,replacement,NULL);
}

NSUInteger WXMessageRenderCount(UIView *host) { WXMessageHost *state=objc_getAssociatedObject(host,WXHostKey); return state.renderCount; }
