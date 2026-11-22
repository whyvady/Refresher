#pragma once
#import <UIKit/UIKit.h>
@interface PSSpecifier : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *name;
- (id)propertyForKey:(NSString *)key;
@end
@interface PSTableCell : UITableViewCell
- (PSSpecifier *)specifier;
- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier;
@end
