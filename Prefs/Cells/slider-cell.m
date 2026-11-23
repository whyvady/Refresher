#import "slider-cell.h"
#import <Preferences/PSSpecifier.h>
#import <Preferences/PSListController.h>

static const CGFloat RFSliderDefaultTitleWidth = 64;
static const CGFloat RFSliderValueWidth = 60;

@interface RFSliderCell ()
@property (nonatomic, strong) UISlider *valueSlider;
@property (nonatomic, assign) NSInteger committed;
@property (nonatomic, assign) CGFloat titleWidth;
@end

@implementation RFSliderCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style
              reuseIdentifier:(NSString *)reuseIdentifier
                    specifier:(PSSpecifier *)specifier {
    self = [super initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:reuseIdentifier specifier:specifier];
    if (self) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _valueSlider = [[UISlider alloc] init];
        _valueSlider.continuous = YES;
        [_valueSlider addTarget:self action:@selector(sliderMoved:) forControlEvents:UIControlEventValueChanged];
        [_valueSlider addTarget:self
                         action:@selector(sliderReleased:)
               forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        [self.contentView addSubview:_valueSlider];
        [self refreshCellContentsWithSpecifier:specifier];
    }
    return self;
}

- (void)showNumber:(NSInteger)number {
    self.detailTextLabel.text = [NSString stringWithFormat:@"%ld pt", (long)number];
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    if (!self.valueSlider) return;
    float minimum = [[specifier propertyForKey:@"min"] floatValue];
    float maximum = [[specifier propertyForKey:@"max"] floatValue];
    self.valueSlider.minimumValue = minimum;
    self.valueSlider.maximumValue = maximum;
    id width = [specifier propertyForKey:@"titleWidth"];
    self.titleWidth = width ? [width doubleValue] : RFSliderDefaultTitleWidth;
    id value = [specifier.target readPreferenceValue:specifier];
    NSInteger number = [value isKindOfClass:[NSNumber class]] ? (NSInteger)lround([value doubleValue]) : (NSInteger)minimum;
    number = MIN((NSInteger)maximum, MAX((NSInteger)minimum, number));
    self.committed = number;
    self.valueSlider.value = number;
    [self showNumber:number];
    id enabledValue = [specifier propertyForKey:@"enabled"];
    BOOL enabled = enabledValue ? [enabledValue boolValue] : YES;
    self.valueSlider.enabled = enabled;
    self.valueSlider.alpha = enabled ? 1.0 : 0.4;
    [self setNeedsLayout];
}

- (void)commit:(NSInteger)number {
    if (number == self.committed) return;
    self.committed = number;
    PSSpecifier *specifier = self.specifier;
    [specifier.target setPreferenceValue:@(number) specifier:specifier];
}

- (void)sliderMoved:(UISlider *)slider {
    NSInteger number = (NSInteger)lround(slider.value);
    slider.value = number;
    [self showNumber:number];
    if (!slider.tracking) [self commit:number];
}

- (void)sliderReleased:(UISlider *)slider {
    [self commit:(NSInteger)lround(slider.value)];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.contentView.bounds;
    CGFloat left = CGRectGetMinX(self.textLabel.frame) + self.titleWidth;
    CGFloat right = CGRectGetMaxX(self.detailTextLabel.frame);
    if (right <= left + RFSliderValueWidth) right = CGRectGetWidth(bounds) - 16;
    CGFloat width = MAX(0, right - RFSliderValueWidth - left);
    self.valueSlider.frame = CGRectMake(left, 0, width, CGRectGetHeight(bounds));
}

@end
