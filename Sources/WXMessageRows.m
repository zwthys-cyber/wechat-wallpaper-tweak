#import "WXMessageRows.h"
#import "WXMessagePresentation.h"
#import "WXMessageTypography.h"
#import "WXCommon.h"
#import <math.h>
#import <string.h>

@interface WXRowMetric : NSObject
@property (nonatomic,weak) id model;
@property CGFloat height;
@property CGFloat shift;
@property CGFloat nativeHeight;
@property CGFloat width;
@property CGFloat fontSize;
@end
@implementation WXRowMetric @end
@interface WXRowBinding : NSObject
@property (nonatomic,weak) UITableView *table;
@property (nonatomic,weak) id source;
@property Ivar ivar;
@property (nonatomic,strong) NSMutableDictionary<NSIndexPath *,WXRowMetric *> *metrics;
@property (nonatomic,strong) NSHashTable *rejectedModels;
@property (nonatomic,copy) CGFloat (^nativeHeight)(NSIndexPath *index);
@property BOOL resolvingNative;
@property BOOL dirty;
@property BOOL scheduled;
@property BOOL updating;
@end
@implementation WXRowBinding
- (instancetype)init { if ((self=[super init])) { _metrics=[NSMutableDictionary dictionary]; _rejectedModels=[NSHashTable weakObjectsHashTable]; } return self; }
@end
static const void *WXRowsKey=&WXRowsKey, *WXHeightOriginalKey=&WXHeightOriginalKey;
static id Value(id object,NSString *key) { @try { return [object valueForKey:key]; } @catch (__unused NSException *e) { return nil; } }
static NSArray *Models(WXRowBinding *state) {
    if (!state.source || !state.ivar) { return nil; }
    id value=object_getIvar(state.source,state.ivar);
    return [value isKindOfClass:NSArray.class]?value:nil;
}
static id Model(WXRowBinding *state,NSIndexPath *index) {
    NSArray *models=Models(state);
    if (index.section!=0 || index.row<0 || (NSUInteger)index.row>=models.count) { return nil; }
    return models[index.row];
}
static BOOL Valid(WXRowBinding *state,NSIndexPath *index,WXRowMetric *metric) {
    return metric.model && Model(state,index)==metric.model && fabs(metric.width-state.table.bounds.size.width)<0.5 && metric.fontSize==WXMessageFontSize();
}
static BOOL InstallHeight(UITableView *table,WXRowBinding *state) {
    id delegate=table.delegate; Class cls=[delegate class]; SEL selector=@selector(tableView:heightForRowAtIndexPath:);
    Method method=class_getInstanceMethod(cls,selector);
    char result[32]={0}; if (method) { method_getReturnType(method,result,sizeof(result)); }
    if (!method || method_getNumberOfArguments(method)!=4 || strcmp(result,@encode(CGFloat))!=0) { return NO; }
    NSValue *saved=objc_getAssociatedObject(cls,WXHeightOriginalKey);
    CGFloat (*original)(id,SEL,UITableView *,NSIndexPath *)=saved?(void *)saved.pointerValue:(void *)method_getImplementation(method);
    if (!saved) {
        IMP replacement=imp_implementationWithBlock(^CGFloat(id target,UITableView *view,NSIndexPath *index) {
            CGFloat native=original(target,selector,view,index);
            WXRowBinding *binding=objc_getAssociatedObject(view,WXRowsKey);
            if (!binding || binding.resolvingNative || !isfinite(native) || native<=0) { return native; }
            WXRowMetric *metric=binding.metrics[index];
            return Valid(binding,index,metric) && fabs(metric.nativeHeight-native)<0.5 ? metric.height:native;
        });
        if (!WXSwizzleInstanceMethod(cls,selector,replacement,NULL)) { return NO; }
        objc_setAssociatedObject(cls,WXHeightOriginalKey,[NSValue valueWithPointer:original],OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    __weak id weakDelegate=delegate; __weak UITableView *weakTable=table; __weak WXRowBinding *weakState=state;
    state.nativeHeight=^CGFloat(NSIndexPath *index) {
        WXRowBinding *binding=weakState; id target=weakDelegate; UITableView *view=weakTable;
        if (!binding || !target || !view) { return 0; }
        BOOL old=binding.resolvingNative; binding.resolvingNative=YES;
        @try { return original(target,selector,view,index); } @finally { binding.resolvingNative=old; }
    };
    return YES;
}
BOOL WXBindMessageRows(UITableView *table,NSArray<UITableViewCell *> *cells) {
    if (!table || table.numberOfSections!=1) { return NO; }
    WXRowBinding *state=objc_getAssociatedObject(table,WXRowsKey);
    if (state && Models(state).count==(NSUInteger)[table numberOfRowsInSection:0]) {
        BOOL valid=YES; NSUInteger checked=0;
        for (UITableViewCell *cell in cells) {
            NSIndexPath *index=[table indexPathForCell:cell]; id model=WXMessageModelForCell(cell);
            if (index && model) { checked++; if (Model(state,index)!=model) { valid=NO; break; } }
        }
        if (valid && checked>0 && InstallHeight(table,state)) { return YES; }
    }
    if (state) { [state.metrics removeAllObjects]; state.dirty=YES; WXCommitMessageRows(table); state.source=nil; state.ivar=NULL; }
    NSUInteger rows=[table numberOfRowsInSection:0];
    if (cells.count<2 || rows<2) { return NO; }
    NSArray *owners=table.dataSource==table.delegate?@[table.dataSource ?: NSNull.null]:@[table.dataSource ?: NSNull.null,table.delegate ?: NSNull.null];
    for (id owner in owners) {
        if (owner==NSNull.null) { continue; }
        for (Class cls=[owner class];cls && cls!=NSObject.class;cls=class_getSuperclass(cls)) {
            unsigned int count=0; Ivar *ivars=class_copyIvarList(cls,&count);
            for (NSUInteger n=0;n<MIN(count,128);n++) {
                Ivar ivar=ivars[n]; const char *type=ivar_getTypeEncoding(ivar); if (!type || type[0]!='@') { continue; }
                id value=object_getIvar(owner,ivar); if (![value isKindOfClass:NSArray.class] || [value count]!=rows) { continue; }
                BOOL valid=YES; NSUInteger checked=0;
                for (UITableViewCell *cell in cells) {
                    NSIndexPath *index=[table indexPathForCell:cell]; id model=WXMessageModelForCell(cell);
                    if (index && model) { checked++; if (index.section || index.row>=rows || value[index.row]!=model) { valid=NO; break; } }
                }
                if (valid && checked>=2) {
                    WXRowBinding *binding=state ?: [WXRowBinding new]; binding.table=table; binding.source=owner; binding.ivar=ivar;
                    if (!InstallHeight(table,binding)) { continue; }
                    objc_setAssociatedObject(table,WXRowsKey,binding,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    WXLog(@"消息行高已验证: source=%@ array=%s visibleModels=%lu",NSStringFromClass([owner class]),ivar_getName(ivar),(unsigned long)checked);
                    free(ivars); return YES;
                }
            }
            free(ivars);
        }
    }
    static NSUInteger logged=0;
    if (logged++<6) { WXLog(@"消息行高保留原生：未验证行号到模型数组的映射，source=%@ delegate=%@",NSStringFromClass([table.dataSource class]),NSStringFromClass([table.delegate class])); }
    return NO;
}
BOOL WXRowContinuesMessage(UITableView *table,NSIndexPath *index,id model,NSInteger direction) {
    WXRowBinding *state=objc_getAssociatedObject(table,WXRowsKey); if (!state || Model(state,index)!=model) { return NO; }
    NSInteger row=index.row+direction; if (row<0) { return NO; }
    id other=Model(state,[NSIndexPath indexPathForRow:row inSection:index.section]);
    return other && [WXMessageIdentityForModel(other) isEqual:WXMessageIdentityForModel(model)];
}
BOOL WXRowJoinsNextMessage(UITableView *table,NSIndexPath *index,id model) {
    WXRowBinding *state=objc_getAssociatedObject(table,WXRowsKey); id next=Model(state,[NSIndexPath indexPathForRow:index.row+1 inSection:index.section]);
    if (!next) { return NO; }
    id a=Value(model,@"messageWrap"),b=Value(next,@"messageWrap");
    NSString *from=Value(a,@"m_nsFromUsr"), *to=Value(a,@"m_nsToUsr");
    double ta=[Value(a,@"m_uiCreateTime") doubleValue],tb=[Value(b,@"m_uiCreateTime") doubleValue];
    return from.length && [from isEqual:Value(b,@"m_nsFromUsr")] && [to isEqual:Value(b,@"m_nsToUsr")] && ta>0 && tb>=ta && tb-ta<=300;
}
CGFloat WXAppliedMessageRowShift(UITableView *table,NSIndexPath *index,id model,CGFloat height,BOOL *applied) {
    WXRowBinding *state=objc_getAssociatedObject(table,WXRowsKey);
    if (!state || !index) { *applied=NO; return 0; }
    WXRowMetric *metric=state.metrics[index];
    *applied=Valid(state,index,metric) && metric.model==model && fabs(metric.height-height)<0.75;
    return *applied?metric.shift:0;
}
void WXProposeMessageRow(UITableView *table,NSIndexPath *index,id model,CGFloat height,CGFloat shift) {
    WXRowBinding *state=objc_getAssociatedObject(table,WXRowsKey);
    if (!state || Model(state,index)!=model || [state.rejectedModels containsObject:model] || !isfinite(height) || height<15 || height>10000) { return; }
    CGFloat native=state.nativeHeight?state.nativeHeight(index):0; if (!isfinite(native) || native<=0) { return; }
    WXRowMetric *old=state.metrics[index];
    if (Valid(state,index,old) && old.model==model && fabs(old.height-height)<0.5 && fabs(old.shift-shift)<0.5 && fabs(old.nativeHeight-native)<0.5) { return; }
    WXRowMetric *metric=[WXRowMetric new]; metric.model=model; metric.height=ceil(height); metric.shift=shift; metric.width=table.bounds.size.width; metric.fontSize=WXMessageFontSize(); metric.nativeHeight=native;
    state.metrics[index]=metric; state.dirty=YES;
}
void WXRejectMessageRow(UITableView *table,NSIndexPath *index,id model) {
    WXRowBinding *state=objc_getAssociatedObject(table,WXRowsKey); if (!state) { return; }
    [state.rejectedModels addObject:model]; [state.metrics removeObjectForKey:index]; state.dirty=YES;
}
void WXCommitMessageRows(UITableView *table) {
    WXRowBinding *state=objc_getAssociatedObject(table,WXRowsKey);
    if (!state.dirty || state.scheduled || state.updating || table.dragging || table.decelerating || table.hasUncommittedUpdates) { return; }
    state.scheduled=YES;
    dispatch_async(dispatch_get_main_queue(),^{
        state.scheduled=NO;
        if (!state.dirty || !state.table || table.dragging || table.decelerating || table.hasUncommittedUpdates) { return; }
        NSIndexPath *anchor=table.indexPathsForVisibleRows.firstObject; id anchorModel=anchor?Model(state,anchor):nil;
        CGFloat relative=anchor?CGRectGetMinY([table rectForRowAtIndexPath:anchor])-table.contentOffset.y:0;
        BOOL bottom=table.contentOffset.y+table.bounds.size.height-table.adjustedContentInset.bottom>=table.contentSize.height-2;
        state.dirty=NO; state.updating=YES;
        @try { [UIView performWithoutAnimation:^{
            [table performBatchUpdates:nil completion:^(__unused BOOL finished) {
                state.updating=NO;
                CGFloat maxOffset=MAX(-table.adjustedContentInset.top,table.contentSize.height-table.bounds.size.height+table.adjustedContentInset.bottom);
                CGFloat offset=table.contentOffset.y;
                if (bottom) { offset=maxOffset; }
                else if (anchorModel && Model(state,anchor)==anchorModel) { offset=CGRectGetMinY([table rectForRowAtIndexPath:anchor])-relative; }
                [table setContentOffset:CGPointMake(table.contentOffset.x,MAX(-table.adjustedContentInset.top,MIN(maxOffset,offset))) animated:NO];
                [table setNeedsLayout]; WXInvalidateMessagePresentations();
            }];
        }]; } @catch (NSException *exception) {
            state.updating=NO; state.dirty=NO; [state.metrics removeAllObjects];
            WXLogException(exception,@"native message row update");
        }
    });
}

void WXResetMessageRows(UITableView *table) {
    WXRowBinding *state=objc_getAssociatedObject(table,WXRowsKey);
    if (!state.metrics.count) { return; }
    [state.metrics removeAllObjects]; state.dirty=YES; WXCommitMessageRows(table);
}
