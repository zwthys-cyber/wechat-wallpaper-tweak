#import <UIKit/UIKit.h>
BOOL WXBindMessageRows(UITableView *table, NSArray<UITableViewCell *> *cells);
BOOL WXRowContinuesMessage(UITableView *table, NSIndexPath *index, id model, NSInteger direction);
BOOL WXRowJoinsNextMessage(UITableView *table, NSIndexPath *index, id model);
CGFloat WXAppliedMessageRowShift(UITableView *table, NSIndexPath *index, id model, CGFloat height, BOOL *applied);
void WXProposeMessageRow(UITableView *table, NSIndexPath *index, id model, CGFloat height, CGFloat shift);
void WXCommitMessageRows(UITableView *table);
void WXRejectMessageRow(UITableView *table, NSIndexPath *index, id model);
void WXResetMessageRows(UITableView *table);
