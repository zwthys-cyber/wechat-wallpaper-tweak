#import <UIKit/UIKit.h>
#import "WXMessageLayout.h"
#import "WXMessagePresentation.h"
#import "WXMessageTheme.h"
#import "WXMessageBubbleHook.h"
#import "WXTelegramScene.h"
#import "WXCommon.h"

// Implemented in SceneSmokeTests.m, matching the supplied device hierarchy.
@interface TextMessageCellView : UIView
@property (nonatomic,strong) UIView *bubble;
@end
@interface RichTextView : UILabel
- (CGRect)frameOfLastLine;
@end
@implementation RichTextView
- (CGRect)frameOfLastLine {
    NSTextStorage *storage=[[NSTextStorage alloc] initWithAttributedString:self.attributedText ?: [[NSAttributedString alloc] initWithString:self.text ?: @"" attributes:@{NSFontAttributeName:self.font}]];
    NSLayoutManager *manager=[NSLayoutManager new]; [storage addLayoutManager:manager];
    NSTextContainer *container=[[NSTextContainer alloc] initWithSize:CGSizeMake(self.bounds.size.width,CGFLOAT_MAX)]; container.lineFragmentPadding=0;
    [manager addTextContainer:container]; [manager ensureLayoutForTextContainer:container];
    if (!manager.numberOfGlyphs) { return CGRectZero; }
    return [manager lineFragmentUsedRectForGlyphAtIndex:manager.numberOfGlyphs-1 effectiveRange:NULL];
}
@end
@interface ImageMessageCellView : UIView @end
@implementation ImageMessageCellView @end
@interface VideoMessageCellView : ImageMessageCellView @end
@implementation VideoMessageCellView @end
@interface VoiceMessageCellView : UIView
@property (nonatomic,strong) UIView *bubble;
- (UIView *)getBgImageView;
@end
@implementation VoiceMessageCellView
- (UIView *)getBgImageView { return self.bubble; }
@end
@interface MMInputMsgReferView : UIView @end
@interface ChatTableViewCell : UITableViewCell
@property (nonatomic,strong) UIView *cellView;
@property (nonatomic,strong) id viewModel;
@end
@implementation ChatTableViewCell
- (void)layoutSubviews { [super layoutSubviews]; self.cellView.frame=self.contentView.bounds; }
@end
@interface WXTapProbe : NSObject
@property NSInteger count;
- (void)tap;
@end
@implementation WXTapProbe
- (void)tap { self.count++; }
@end
static NSUInteger WXCheckCount=0;
static void Require(BOOL pass,NSString *description) {
    WXCheckCount++;
    if (!pass) {
        [description writeToFile:[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/message-regression-failure.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        fprintf(stderr,"FAIL: %s\n",description.UTF8String); exit(1);
    }
}
static id FixtureModel(unsigned long long identity,BOOL outgoing) {
    id model=[NSClassFromString(@"SceneModel") new], message=[NSClassFromString(@"SceneMessage") new];
    [message setValue:outgoing?@"self":@"peer" forKey:@"m_nsFromUsr"];
    [message setValue:outgoing?@"peer":@"self" forKey:@"m_nsToUsr"];
    [message setValue:@(identity) forKey:@"m_n64MesSvrID"];
    [message setValue:@(1795900000+identity*30) forKey:@"m_uiCreateTime"];
    [model setValue:message forKey:@"messageWrap"]; [model setValue:@(outgoing) forKey:@"isSender"];
    return model;
}
static ChatTableViewCell *TextCell(CGFloat y,CGFloat width,NSString *text,id model,CGFloat *height) {
    RichTextView *rich=[RichTextView new]; rich.font=[UIFont systemFontOfSize:14]; rich.numberOfLines=0; rich.userInteractionEnabled=YES;
    NSMutableAttributedString *attributed=[[NSMutableAttributedString alloc] initWithString:text attributes:@{NSFontAttributeName:rich.font}];
    NSRange link=[text rangeOfString:@"https://v.douyin.com/test/"];
    if (link.location!=NSNotFound) { [attributed addAttribute:NSLinkAttributeName value:@"https://v.douyin.com/test/" range:link]; }
    rich.attributedText=attributed;
    CGFloat contentWidth=MIN(275,width-128);
    CGRect measured=[attributed boundingRectWithSize:CGSizeMake(contentWidth,CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin|NSStringDrawingUsesFontLeading context:nil];
    CGFloat richHeight=MAX(20,ceil(measured.size.height));
    *height=richHeight+37;
    ChatTableViewCell *cell=[[ChatTableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.frame=CGRectMake(0,y,width,*height); cell.contentView.frame=cell.bounds;
    TextMessageCellView *root=[[TextMessageCellView alloc] initWithFrame:cell.bounds]; cell.cellView=root; [cell.contentView addSubview:root];
    CGFloat bodyWidth=contentWidth+24, x=[[model valueForKey:@"isSender"] boolValue]?width-64-bodyWidth:64;
    UIView *body=[[UIView alloc] initWithFrame:CGRectMake(x,5,bodyWidth,richHeight+20)]; [root addSubview:body];
    root.bubble=[[UIImageView alloc] initWithFrame:body.bounds]; [body addSubview:root.bubble];
    rich.frame=CGRectMake(12,10,contentWidth,richHeight); [body addSubview:rich];
    cell.viewModel=model; WXCaptureMessageModel(cell,model); return cell;
}
static void NarrowNativeTail(ChatTableViewCell *cell) {
    UIView *body=((TextMessageCellView *)cell.cellView).bubble.superview;
    CGFloat width=20;
    for (UIView *child in body.subviews) { if ([child isKindOfClass:RichTextView.class]) { width=MAX(width,ceil(((RichTextView *)child).attributedText.size.width)); } }
    CGRect frame=body.frame; frame.size.width=width+24; frame.origin.x=cell.bounds.size.width-64-frame.size.width; body.frame=frame;
    ((TextMessageCellView *)cell.cellView).bubble.frame=body.bounds;
    for (UIView *child in body.subviews) { if ([child isKindOfClass:RichTextView.class]) { CGRect text=child.frame; text.size.width=width; child.frame=text; } }
}
@interface WXFixtureTableSource : NSObject <UITableViewDataSource,UITableViewDelegate>
@property (nonatomic,strong) NSArray *models;
@end
@implementation WXFixtureTableSource
- (instancetype)init { if ((self=[super init])) { NSMutableArray *models=[NSMutableArray array]; for (NSUInteger row=0;row<20;row++) { [models addObject:FixtureModel(900+row/2,YES)]; } _models=models; } return self; }
- (CGFloat)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)index { return 100; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return 20; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)index {
    CGFloat height=0;
    ChatTableViewCell *cell=TextCell(0,table.bounds.size.width,index.row%2?@"看 TA 直播 🤔 👨‍👩‍👧‍👦":@"【直播分享】点击打开 👉 https://v.douyin.com/test/ 或长按复制这条消息，打开抖音",self.models[index.row],&height);
    if (index.row%2) { NarrowNativeTail(cell); }
    return cell;
}
@end
static void DrainLayout(void) { [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.6]]; }
static NSArray<UIView *> *Find(UIView *view,NSString *identifier) {
    NSMutableArray *found=[NSMutableArray array];
    if ([view.accessibilityIdentifier isEqual:identifier]) { [found addObject:view]; }
    for (UIView *child in view.subviews) { [found addObjectsFromArray:Find(child,identifier)]; }
    return found;
}
static RichTextView *FirstRich(UIView *view) {
    if ([view isKindOfClass:RichTextView.class]) { return (id)view; }
    for (UIView *child in view.subviews) { RichTextView *rich=FirstRich(child); if (rich) { return rich; } } return nil;
}
static void SaveSnapshot(UIView *host,NSString *name) {
    UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:host.bounds.size];
    UIImage *image=[renderer imageWithActions:^(UIGraphicsImageRendererContext *context) { [host.layer renderInContext:context.CGContext]; }];
    NSString *path=[NSHomeDirectory() stringByAppendingPathComponent:[@"Documents/" stringByAppendingString:name]];
    [UIImagePNGRepresentation(image) writeToFile:path atomically:YES];
}
void RunMessageLayoutChecks(void) {
    WXSetTelegramSceneEnabled(YES); WXSetMessageBubbleInfoEnabled(YES); WXSetMessageBubbleRoundedBubblesEnabled(YES);
    WXResetMessageTheme(NO); WXResetMessageTheme(YES);
    for (NSNumber *widthValue in @[@320,@390,@430,@768]) {
        CGFloat width=widthValue.doubleValue;
        for (NSNumber *out in @[@NO,@YES]) {
            WXMessageLayoutInput *i=[WXMessageLayoutInput new];
            i.available=CGRectMake(8,0,width-16,160); i.nativeBubble=CGRectMake(60,5,width-124,110);
            i.content=CGRectInset(i.nativeBubble,12,10); i.lastLine=CGRectMake(72,85,width-148,20);
            i.lastLineKnown=YES; i.outgoing=out.boolValue; i.metadataSize=CGSizeMake(45,14);
            WXMessageLayoutResult *r=WXLayoutMessage(i);
            Require(r.fits,@"URL/footer plan fits available message row");
            Require(CGRectContainsRect(r.bubble,r.metadata),@"footer is entirely inside message outline");
            CGRect last=CGRectOffset(i.lastLine,r.contentShiftX,0);
            Require(!CGRectIntersectsRect(last,r.metadata),@"metadata never intersects the last native text line");
            i.lastLineKnown=NO; r=WXLayoutMessage(i);
            Require(!r.inlineMetadata && r.fits,@"opaque rich layout gets a separate footer");
            i.available=CGRectMake(8,0,width-16,60); r=WXLayoutMessage(i);
            Require(!r.fits && r.requiredHeight>0,@"insufficient row height fails rather than clamping over text");
        }
    }
    UIView *host=[[UIView alloc] initWithFrame:CGRectMake(0,0,430,900)]; host.backgroundColor=WXColorFromHex(@"#718A8B");
    UIWindow *window=[[UIWindow alloc] initWithFrame:host.bounds];
    UIViewController *controller=[UIViewController new]; controller.view=host;
    window.rootViewController=controller; window.overrideUserInterfaceStyle=UIUserInterfaceStyleLight; [window makeKeyAndVisible]; [window layoutIfNeeded];
    NSMutableArray<ChatTableViewCell *> *cells=[NSMutableArray array]; CGFloat y=0,h=0;
    id outgoing=FixtureModel(1,YES);
    ChatTableViewCell *first=TextCell(y,430,@"【直播分享】点击打开 👉 https://v.douyin.com/test/ 或长按复制这条消息，打开抖音",outgoing,&h); y+=h; [cells addObject:first];
    // Native segmentation: a second Cell has a distinct view model/wrap
    // instance but the same server ID and conversation, proving entity merge.
    ChatTableViewCell *last=TextCell(y,430,@"看 TA 直播 🤔 👨‍👩‍👧‍👦",FixtureModel(1,YES),&h); y+=h; [cells addObject:last];
    ChatTableViewCell *second=TextCell(y,430,@"第二条抖音分享 https://v.douyin.com/test/ 包含普通文字和 Emoji 🙂",FixtureModel(2,YES),&h); y+=h; [cells addObject:second];
    ChatTableViewCell *secondTail=TextCell(y,430,@"音，看 TA 直播",FixtureModel(2,YES),&h); y+=h; [cells addObject:secondTail];
    ChatTableViewCell *incoming=TextCell(y,430,@"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",FixtureModel(3,NO),&h); y+=h; [cells addObject:incoming];
    NarrowNativeTail(last); NarrowNativeTail(secondTail);
    for (ChatTableViewCell *cell in cells) { [host addSubview:cell]; }
    RichTextView *nativeRich=FirstRich(first.cellView); NSString *nativeText=nativeRich.attributedText.string;
    NSAttributedString *nativeAttributes=[nativeRich.attributedText copy]; CGRect nativeRichFrame=nativeRich.frame;
    WXTapProbe *probe=[WXTapProbe new]; UIButton *nativeAction=[UIButton new];
    [nativeAction addTarget:probe action:@selector(tap) forControlEvents:UIControlEventTouchUpInside]; [nativeRich.superview addSubview:nativeAction];
    WXRenderMessageCells(cells,host);
    Require(Find(host,@"wx.message.background").count==3,@"two segmented long messages plus one incoming message own exactly three outlines");
    Require(Find(host,@"wx.message.metadata").count==3,@"one metadata container per entity, not per native fragment");
    Require(fabs(CGRectGetMinX([FirstRich(first.cellView) convertRect:FirstRich(first.cellView).bounds toView:host])-CGRectGetMinX([FirstRich(last.cellView) convertRect:FirstRich(last.cellView).bounds toView:host]))<0.5,@"narrow continuation aligns to its message paragraph rather than the outgoing edge");
    Require(((TextMessageCellView *)first.cellView).bubble.alpha==0 && ((TextMessageCellView *)last.cellView).bubble.alpha==0,@"both native fragment backgrounds are hidden together");
    Require([nativeRich.attributedText.string isEqual:nativeText] && CGRectEqualToRect(nativeRich.frame,nativeRichFrame),@"message content and native rich view size are unchanged");
    NSRange link=[nativeText rangeOfString:@"https://v.douyin.com/test/"];
    Require([[nativeRich.attributedText attribute:NSLinkAttributeName atIndex:link.location effectiveRange:NULL] isEqual:@"https://v.douyin.com/test/"],@"link target survives themed rendering");
    Require([nativeRich.tintColor isEqual:[WXMessageTheme themeForOutgoing:YES traits:nativeRich.traitCollection].link],@"native link tint follows the independent message theme");
    [nativeAction sendActionsForControlEvents:UIControlEventTouchUpInside]; Require(probe.count==1,@"native action target survives entity composition");
    CGRect background=Find(host,@"wx.message.background").firstObject.frame;
    for (NSInteger pass=0;pass<25;pass++) { WXRenderMessageCells(cells,host); }
    Require(Find(host,@"wx.message.background").count==3 && Find(host,@"wx.message.metadata").count==3,@"25 layouts never duplicate backgrounds or metadata");
    Require(CGRectEqualToRect(Find(host,@"wx.message.background").firstObject.frame,background),@"repeated layout does not accumulate offsets or size");
    for (UIView *m in Find(host,@"wx.message.metadata")) {
        Require(((UILabel *)[m valueForKey:@"timeLabel"]).font.pointSize==11,@"metadata uses regular 11 point type");
        CAShapeLayer *status=[m valueForKey:@"statusLayer"];
        Require(CGPathIsEmpty(status.path),@"unknown delivery state never fabricates a check or read status");
    }
    SaveSnapshot(host,@"message-regression-light.png");
    CGColorRef light=CGColorRetain(((CAShapeLayer *)Find(host,@"wx.message.background").firstObject.layer.sublayers.firstObject).fillColor);
    window.overrideUserInterfaceStyle=UIUserInterfaceStyleDark; [window layoutIfNeeded];
    WXRenderMessageCells(cells,host);
    CGColorRef dark=((CAShapeLayer *)Find(host,@"wx.message.background").firstObject.layer.sublayers.firstObject).fillColor;
    Require(!CGColorEqualToColor(light,dark),@"outgoing bubble theme changes on appearance refresh"); CGColorRelease(light);
    SaveSnapshot(host,@"message-regression-dark.png");
    WXSetMessageThemeColor(@"#112233",@"outgoing",YES);
    WXRenderMessageCells(cells,host);
    Require(CGColorEqualToColor(((CAShapeLayer *)Find(host,@"wx.message.background").firstObject.layer.sublayers.firstObject).fillColor,WXColorFromHex(@"#112233").CGColor),@"custom dark palette survives rebuild");
    WXResetMessageTheme(YES);
    WXSetMessageBubbleRoundedBubblesEnabled(NO); WXSetMessageBubbleInfoEnabled(NO); WXRenderMessageCells(cells,host);
    Require(Find(host,@"wx.message.background").count==0 && Find(host,@"wx.message.metadata").count==0,@"disabling rendering removes owned views");
    Require([nativeRich.attributedText isEqualToAttributedString:nativeAttributes] && ((TextMessageCellView *)first.cellView).bubble.alpha==1,@"disabling restores exact original attributed content and native background");
    WXSetMessageBubbleRoundedBubblesEnabled(YES); WXSetMessageBubbleInfoEnabled(YES);
    // Reuse a former outgoing segment for a different incoming entity.
    id reused=FixtureModel(40,NO); first.viewModel=reused; WXCaptureMessageModel(first,reused);
    WXRenderMessageCells(cells,host);
    Require(Find(host,@"wx.message.background").count==4 && Find(host,@"wx.message.metadata").count==4,@"reuse splits entity ownership without stale metadata");
    // Media retains its actual image instead of replacing it with a bubble.
    UIView *mediaHost=[[UIView alloc] initWithFrame:CGRectMake(0,0,430,220)];
    ChatTableViewCell *mediaCell=[[ChatTableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil]; mediaCell.frame=mediaHost.bounds; mediaCell.contentView.frame=mediaCell.bounds;
    ImageMessageCellView *mediaRoot=[[ImageMessageCellView alloc] initWithFrame:mediaCell.bounds]; mediaCell.cellView=mediaRoot; [mediaCell.contentView addSubview:mediaRoot];
    UIImageView *photo=[[UIImageView alloc] initWithFrame:CGRectMake(64,5,220,160)]; photo.backgroundColor=UIColor.orangeColor; [mediaRoot addSubview:photo];
    [mediaHost addSubview:mediaCell]; WXCaptureMessageModel(mediaCell,FixtureModel(80,NO)); WXRenderMessageCells(@[mediaCell],mediaHost);
    Require(Find(mediaHost,@"wx.message.background").count==0 && Find(mediaHost,@"wx.message.metadata").count==1 && photo.alpha==1,@"photo stays native with one overlay metadata container");
    // A quoted reply keeps its native tap target and two rich text regions.
    UIView *quoteHost=[[UIView alloc] initWithFrame:CGRectMake(0,0,430,120)];
    ChatTableViewCell *quoteCell=TextCell(0,430,@"引用回复",FixtureModel(81,YES),&h);
    quoteCell.frame=CGRectMake(0,0,430,110); quoteCell.contentView.frame=quoteCell.bounds; quoteCell.cellView.frame=quoteCell.bounds;
    MMInputMsgReferView *quote=[[MMInputMsgReferView alloc] initWithFrame:CGRectMake(221,55,145,32)];
    RichTextView *quoted=[[RichTextView alloc] initWithFrame:CGRectMake(12,8,121,16)]; quoted.font=[UIFont systemFontOfSize:12]; quoted.text=@"引用原文"; [quote addSubview:quoted];
    [quoteCell.cellView addSubview:quote]; [quoteHost addSubview:quoteCell]; WXRenderMessageCells(@[quoteCell],quoteHost);
    Require(Find(quoteHost,@"wx.message.background").count==1 && Find(quoteHost,@"wx.message.metadata").count==1,@"quoted reply uses one entity outline and one footer");
    UIView *quoteFooter=Find(quoteHost,@"wx.message.metadata").firstObject;
    Require(CGRectGetMinY(quoteFooter.frame)>CGRectGetMaxY([quoted convertRect:quoted.bounds toView:quoteHost]),@"quote footer is below its actual rich text");
    Require(quote.superview==quoteCell.cellView && [quoted.text isEqual:@"引用原文"],@"native quote hierarchy and content are retained");
    // Multiple native rich blocks inside a single very long message.
    UIView *longHost=[[UIView alloc] initWithFrame:CGRectMake(0,0,430,1200)];
    ChatTableViewCell *longCell=TextCell(0,430,@"https://v.douyin.com/test/",FixtureModel(82,NO),&h);
    longCell.frame=longHost.bounds; longCell.contentView.frame=longCell.bounds; longCell.cellView.frame=longCell.bounds;
    UIView *longBody=((TextMessageCellView *)longCell.cellView).bubble.superview;
    CGRect longFrame=longBody.frame; longFrame.size.height=1120; longBody.frame=longFrame;
    RichTextView *block=[[RichTextView alloc] initWithFrame:CGRectMake(12,60,275,1000)]; block.text=[@"超长内容 Emoji 🙂 URL https://v.douyin.com/test/\n" stringByPaddingToLength:1800 withString:@"混合富文本🙂\n" startingAtIndex:0]; block.font=[UIFont systemFontOfSize:14]; block.numberOfLines=0;
    [longBody addSubview:block];
    UIButton *expand=[[UIButton alloc] initWithFrame:CGRectMake(12,1080,100,28)]; [expand setTitle:@"展开" forState:UIControlStateNormal]; [expand addTarget:probe action:@selector(tap) forControlEvents:UIControlEventTouchUpInside]; [longBody addSubview:expand]; [expand layoutIfNeeded];
    [longHost addSubview:longCell]; WXRenderMessageCells(@[longCell],longHost);
    Require(Find(longHost,@"wx.message.background").count==1 && Find(longHost,@"wx.message.metadata").count==1,@"thousand-point message with multiple rich blocks has one complete outline");
    Require(CGRectGetMinY(Find(longHost,@"wx.message.metadata").firstObject.frame)>1000,@"footer follows final block instead of first rich view");
    Require(CGRectGetMinY(Find(longHost,@"wx.message.metadata").firstObject.frame)>CGRectGetMaxY([expand convertRect:expand.bounds toView:longHost]),@"metadata reserves native expand control instead of overlapping its hit area");
    UIView *voiceHost=[[UIView alloc] initWithFrame:CGRectMake(0,0,430,80)];
    ChatTableViewCell *voiceCell=[[ChatTableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil]; voiceCell.frame=voiceHost.bounds; voiceCell.contentView.frame=voiceCell.bounds;
    VoiceMessageCellView *voiceRoot=[[VoiceMessageCellView alloc] initWithFrame:voiceCell.bounds]; voiceCell.cellView=voiceRoot; [voiceCell.contentView addSubview:voiceRoot];
    UIView *voiceBody=[[UIView alloc] initWithFrame:CGRectMake(64,5,200,48)]; [voiceRoot addSubview:voiceBody]; voiceRoot.bubble=[[UIImageView alloc] initWithFrame:voiceBody.bounds]; [voiceBody addSubview:voiceRoot.bubble];
    RichTextView *duration=[[RichTextView alloc] initWithFrame:CGRectMake(12,8,60,20)]; duration.font=[UIFont systemFontOfSize:14]; duration.text=@"0:23"; [voiceBody addSubview:duration];
    UIButton *play=[[UIButton alloc] initWithFrame:CGRectMake(80,8,24,24)]; [play addTarget:probe action:@selector(tap) forControlEvents:UIControlEventTouchUpInside]; [voiceBody addSubview:play]; [voiceHost addSubview:voiceCell];
    WXCaptureMessageModel(voiceCell,FixtureModel(83,NO)); WXRenderMessageCells(@[voiceCell],voiceHost);
    Require(Find(voiceHost,@"wx.message.background").count==1 && Find(voiceHost,@"wx.message.metadata").count==1,@"voice adapter retains native content with one footer");
    [play sendActionsForControlEvents:UIControlEventTouchUpInside]; Require(probe.count==2,@"native voice playback action remains attached");
    WXRestoreMessagePresentation(mediaCell);
    VideoMessageCellView *videoRoot=[[VideoMessageCellView alloc] initWithFrame:mediaCell.bounds]; mediaCell.cellView=videoRoot; [mediaRoot removeFromSuperview]; [mediaCell.contentView addSubview:videoRoot]; [videoRoot addSubview:photo];
    WXRenderMessageCells(@[mediaCell],mediaHost);
    Require(Find(mediaHost,@"wx.message.metadata").count==1 && photo.superview==videoRoot,@"video adapter retains media view and singular metadata");
    id statusModel=second.viewModel;
    [statusModel setValue:@YES forKey:@"isSendSuccess"]; WXRenderMessageCells(cells,host);
    UIView *statusView=Find(host,@"wx.message.metadata")[2];
    Require(!CGPathIsEmpty(((CAShapeLayer *)[statusView valueForKey:@"statusLayer"]).path),@"explicit native success draws a vector check");
    Require(![((UILabel *)[statusView valueForKey:@"timeLabel"]).text containsString:@"✓"],@"status is never an ordinary checkmark text character");
    [statusModel setValue:@YES forKey:@"isShowSendingView"]; WXRenderMessageCells(cells,host);
    statusView=Find(host,@"wx.message.metadata")[2];
    Require(!CGPathIsEmpty(((CAShapeLayer *)[statusView valueForKey:@"statusLayer"]).path),@"native sending flag draws the measured vector clock");
    [statusModel setValue:@YES forKey:@"isShowSendFailView"]; WXRenderMessageCells(cells,host);
    statusView=Find(host,@"wx.message.metadata")[2];
    Require(CGColorEqualToColor(((CAShapeLayer *)[statusView valueForKey:@"statusLayer"]).strokeColor,UIColor.systemRedColor.CGColor),@"native failure flag draws the vector error indicator");
    [statusModel setValue:@NO forKey:@"isSendSuccess"]; [statusModel setValue:@NO forKey:@"isShowSendingView"]; [statusModel setValue:@NO forKey:@"isShowSendFailView"];
    // Legacy modes cannot enable artificial double checks after migration.
    WXSetMessageBubbleStatusMode(WXMessageBubbleStatusModeDoubleCheck);
    Require(WXMessageBubbleStatusModeValue()==WXMessageBubbleStatusModeReal,@"legacy fake read preference resolves to native state only");
    // Complete hook chain: original setter/layout plus restoration and reuse.
    WXInstallMessageBubbleHooks(); WXInstallMessageBubbleHooks();
    [first setViewModel:FixtureModel(90,NO)]; [first setNeedsLayout]; [first layoutIfNeeded];
    Require(WXMessageModelForCell(first)==first.viewModel,@"installed lifecycle captures real model exactly once");
    [first setViewModel:nil]; [first setNeedsLayout]; [first layoutIfNeeded];
    Require(WXMessageModelForCell(first)==nil,@"nil reuse clears captured entity");
    // Exercise the actual table coordinator, not only its synchronous entry.
    UITableView *table=[[UITableView alloc] initWithFrame:CGRectMake(0,0,430,320) style:UITableViewStylePlain];
    table.rowHeight=100; table.estimatedRowHeight=0;
    WXFixtureTableSource *source=[WXFixtureTableSource new]; table.dataSource=source; table.delegate=source;
    UIViewController *tableController=[UIViewController new]; tableController.view=table;
    UIWindow *tableWindow=[[UIWindow alloc] initWithFrame:table.frame]; tableWindow.rootViewController=tableController;
    [tableWindow makeKeyAndVisible]; [table reloadData]; [table layoutIfNeeded]; DrainLayout();
    Require(table.visibleCells.count>0,@"real UITableView fixture has visible native cells");
    Require([table rectForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]].size.height<100,@"verified row delegate removes native fragment padding");
    SaveSnapshot(tableWindow,@"message-regression-table-light.png");
    NSUInteger idleCount=WXMessageRenderCount(table); DrainLayout();
    Require(WXMessageRenderCount(table)-idleCount<6,@"idle table settles instead of continuously relaying out");
    for (UITableViewCell *cell in table.visibleCells) {
        RichTextView *rich=FirstRich([(ChatTableViewCell *)cell cellView]);
        CGRect textRect=[rich convertRect:rich.bounds toView:cell];
        Require(CGRectContainsRect(CGRectInset(cell.bounds,-0.5,-0.5),textRect),@"compaction keeps native rich-text hit bounds within its own cell");
    }
    NSMutableSet *visibleIDs=[NSMutableSet set];
    for (UITableViewCell *cell in table.visibleCells) { NSIndexPath *index=[table indexPathForCell:cell]; if (index.row%2==1) { [visibleIDs addObject:[WXMessageModelForCell(cell) valueForKeyPath:@"messageWrap.m_n64MesSvrID"]]; } }
    Require(Find(table,@"wx.message.metadata").count==visibleIDs.count,@"coalesced table hook renders one footer per visible message ID");
    [table setContentOffset:CGPointMake(0,600) animated:NO]; [table layoutIfNeeded]; DrainLayout();
    [visibleIDs removeAllObjects];
    for (UITableViewCell *cell in table.visibleCells) { NSIndexPath *index=[table indexPathForCell:cell]; if (index.row%2==1) { [visibleIDs addObject:[WXMessageModelForCell(cell) valueForKeyPath:@"messageWrap.m_n64MesSvrID"]]; } }
    Require(Find(table,@"wx.message.metadata").count==visibleIDs.count,@"scroll replaces old entity metadata without duplicates");
    tableWindow.overrideUserInterfaceStyle=UIUserInterfaceStyleDark; [tableWindow layoutIfNeeded]; DrainLayout();
    Require(Find(table,@"wx.message.metadata").count==visibleIDs.count,@"system appearance refresh preserves singular metadata after scrolling");
    SaveSnapshot(tableWindow,@"message-regression-table-dark.png");
    WXSetMessageBubbleRoundedBubblesEnabled(NO); WXSetMessageBubbleInfoEnabled(NO); DrainLayout();
    Require(fabs([table rectForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]].size.height-100)<0.5,@"disabling layout restores original native row height");
    WXSetMessageBubbleRoundedBubblesEnabled(YES); WXSetMessageBubbleInfoEnabled(YES);
    tableWindow.hidden=YES; window.hidden=YES;
    // Single continuous closed path, varying size, neighbor state and side.
    for (NSNumber *out in @[@NO,@YES]) { for (NSNumber *next in @[@NO,@YES]) {
        UIBezierPath *path=WXMessageOutline(CGRectMake(7,1,200,80),out.boolValue,YES,next.boolValue);
        Require(CGPathContainsPoint(path.CGPath,NULL,CGPointMake(100,40),NO),@"vector outline contains message body");
        CGRect bounds=CGPathGetBoundingBox(path.CGPath);
        Require(bounds.size.width<214 && bounds.size.height<84,@"tail is bounded and integrated with the body");
    }}
    NSString *report=[NSString stringWithFormat:@"%lu message layout assertions passed. Includes multi-cell entity IDs, URLs/emoji, no fake receipts, 25-pass idempotence, reuse, themes, links and media.\nReal WeChat runtime remains a separate device acceptance step.\n",(unsigned long)WXCheckCount];
    [report writeToFile:[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/message-regression-report.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    NSLog(@"%@",report);
}
