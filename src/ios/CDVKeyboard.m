/*
 Licensed to the Apache Software Foundation (ASF) under one
 or more contributor license agreements.  See the NOTICE file
 distributed with this work for additional information
 regarding copyright ownership.  The ASF licenses this file
 to you under the Apache License, Version 2.0 (the
 "License"); you may not use this file except in compliance
 with the License.  You may obtain a copy of the License at

 http://www.apache.org/licenses/LICENSE-2.0

 Unless required by applicable law or agreed to in writing,
 software distributed under the License is distributed on an
 "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
 KIND, either express or implied.  See the License for the
 specific language governing permissions and limitations
 under the License.
 */

#import "CDVKeyboard.h"
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#import <Cordova/CDVAvailability.h>
#if __has_include(<Cordova/CDVSettingsDictionary.h>)
#import <Cordova/CDVSettingsDictionary.h>
#else
#import <Cordova/NSDictionary+CordovaPreferences.h>
#endif
#import <objc/runtime.h>

static NSString *const WKClassString = @"WKContentView";
static NSString *const UITraitsClassString = @"UITextInputTraits";

@interface CDVKeyboard ()

@property(nonatomic, readwrite, assign) BOOL keyboardIsVisible;
@property(readwrite, assign, nonatomic) BOOL keyboardShrinksView;
@property(readwrite, assign, nonatomic) BOOL hideFormAccessoryBar;
@property(readwrite, assign, nonatomic) BOOL keyboardDisablesScrolling;
@property(readwrite, assign, nonatomic) UIKeyboardAppearance keyboardAppearance;

@end

@implementation CDVKeyboard

#pragma mark CordovaHelper
- (void)fireWindowEvent:(NSString *)event {
    NSString *js = [NSString stringWithFormat:@"cordova.fireWindowEvent('%@')", event];
    // Don't schedule the js in the run loop so the the window event handler can handle the events
    // as soon as possible.
    [self.commandDelegate evalJs:js scheduledOnRunLoop:NO];
}

#pragma mark Initialize

- (void)pluginInitialize {
    // CDVSettingsDictionary on cordova-ios 8+, NSDictionary before
    __auto_type settings = self.commandDelegate.settings;

    self.keyboardShrinksView = [settings cordovaBoolSettingForKey:@"KeyboardShrinksView"
                                                     defaultValue:YES];

    BOOL hide = [settings cordovaBoolSettingForKey:@"HideKeyboardFormAccessoryBar"
                                      defaultValue:YES];
    [self setHideFormAccessoryBar:hide];

    BOOL disabled = [settings cordovaBoolSettingForKey:@"KeyboardDisablesScrolling"
                                          defaultValue:YES];
    [self setKeyboardDisablesScrolling:disabled];

    NSString *keyboardStyle = [settings cordovaSettingForKey:@"KeyboardStyle"];

    if (keyboardStyle) {
        [self setKeyboardAppearanceForStyle:keyboardStyle];
    }

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];

    [nc addObserver:self
           selector:@selector(onKeyboardWillHide:)
               name:UIKeyboardWillHideNotification
             object:nil];
    [nc addObserver:self
           selector:@selector(onKeyboardDidHide:)
               name:UIKeyboardDidHideNotification
             object:nil];
    [nc addObserver:self
           selector:@selector(onKeyboardWillShow:)
               name:UIKeyboardWillShowNotification
             object:nil];
    [nc addObserver:self
           selector:@selector(onKeyboardDidShow:)
               name:UIKeyboardDidShowNotification
             object:nil];
    [nc addObserver:self
           selector:@selector(onKeyboardWillChangeFrame:)
               name:UIKeyboardWillChangeFrameNotification
             object:nil];

    // Prevent WKWebView to resize window
    [nc removeObserver:self.webView name:UIKeyboardWillHideNotification object:nil];
    [nc removeObserver:self.webView name:UIKeyboardWillShowNotification object:nil];
    [nc removeObserver:self.webView name:UIKeyboardWillChangeFrameNotification object:nil];
    [nc removeObserver:self.webView name:UIKeyboardDidChangeFrameNotification object:nil];
}

#pragma mark KeyboardEvents

- (void)onKeyboardWillShow:(NSNotification *)notification {
    [self fireWindowEvent:@"keyboardWillShow"];
    self.keyboardIsVisible = YES;
}
- (void)onKeyboardDidShow:(NSNotification *)notification {
    [self fireWindowEvent:@"keyboardDidShow"];
}
- (void)onKeyboardWillHide:(NSNotification *)notification {
    [self fireWindowEvent:@"keyboardWillHide"];
    self.keyboardIsVisible = NO;
}
- (void)onKeyboardDidHide:(NSNotification *)notification {
    [self fireWindowEvent:@"keyboardDidHide"];
}
- (void)onKeyboardWillChangeFrame:(NSNotification *)notification {
    // If the view is not visible, we should do nothing. E.g. if the inappbrowser
    // is open.
    if (!(self.viewController.isViewLoaded && self.viewController.view.window)) {
        return;
    }

    // Note: we check for _keyboardShrinksView at this point instead of the
    // beginning of the method to handle the case where the user disabled
    // shrinkView while the keyboard is showing.
    if (!_keyboardShrinksView) {
        return;
    }

    // Delay the actual resizing so the will show/hide events fire first.
    [self performSelector:@selector(resizeView:) withObject:notification afterDelay:0];
}

#pragma mark KeyboardAppearance

- (void)setKeyboardAppearance:(UIKeyboardAppearance)keyboardAppearance {
    if (keyboardAppearance == _keyboardAppearance) {
        return;
    }

    IMP appearanceImpl = imp_implementationWithBlock(^(id _s) {
      return keyboardAppearance;
    });
    char types[16];
    snprintf(types, sizeof(types), "%s@:", @encode(UIKeyboardAppearance));

    for (NSString *classString in @[ WKClassString, UITraitsClassString ]) {
        Class class = NSClassFromString(classString);
        SEL selector = @selector(keyboardAppearance);
        Method method = class_getInstanceMethod(class, selector);

        if (method != NULL) {
            method_setImplementation(method, appearanceImpl);
        } else {
            class_addMethod(class, selector, appearanceImpl, types);
        }
    }

    _keyboardAppearance = keyboardAppearance;
}

- (void)setKeyboardAppearanceForStyle:(NSString *)style {
    UIKeyboardAppearance appearance = UIKeyboardAppearanceLight;
    if ([[style lowercaseString] isEqualToString:@"dark"]) {
        appearance = UIKeyboardAppearanceDark;
    }
    [self setKeyboardAppearance:appearance];
}

#pragma mark HideFormAccessoryBar

static IMP WKOriginalImp;

- (void)setHideFormAccessoryBar:(BOOL)hideFormAccessoryBar {
    if (hideFormAccessoryBar == _hideFormAccessoryBar) {
        return;
    }

    Method WKMethod =
        class_getInstanceMethod(NSClassFromString(WKClassString), @selector(inputAccessoryView));

    if (hideFormAccessoryBar) {
        // The swizzle is process-wide, so only remember the real implementation once.
        if (WKOriginalImp == NULL) {
            WKOriginalImp = method_getImplementation(WKMethod);
        }

        IMP hideFormAccessoryBarImpl = imp_implementationWithBlock(^(id _s) {
          return nil;
        });

        method_setImplementation(WKMethod, hideFormAccessoryBarImpl);
    } else if (WKOriginalImp != NULL) {
        method_setImplementation(WKMethod, WKOriginalImp);
    }

    _hideFormAccessoryBar = hideFormAccessoryBar;
}

#pragma mark KeyboardShrinksView

- (CGFloat)calculateFrameHeight:(NSNotification *)notification {
    UIScreen *screen = self.webView.window.screen;
    CGFloat superviewFrameHeight = self.webView.superview.frame.size.height;
    if (screen == nil) {
        return superviewFrameHeight;
    }

    CGRect keyboardEndFrame =
        [[notification.userInfo valueForKey:UIKeyboardFrameEndUserInfoKey] CGRectValue];

    // NOTE: Detect if the keyboard is attached or floating.
    // If the keyboard is floating its frame should not match the screen bounds.
    BOOL keyboardAttached = screen.bounds.origin.x == keyboardEndFrame.origin.x &&
                            screen.bounds.size.width == keyboardEndFrame.size.width;

    // NOTE: If the keyboard is floating (not attached) we reset the view height.
    if (!keyboardAttached) {
        return superviewFrameHeight;
    }

    // NOTE: We set the web view height to the y position of the keyboard,
    // this should prevent an error in the calculation being carried over.
    // (e.g. the view could already be changed because we call this with a delay)
    // The keyboard frame is in screen coordinates, so we convert it to the web view
    // to account for the view position on the screen.
    // (e.g. the statusbar or the "Slide Over" multitask mode on iPads)
    CGRect keyboardFrame = [self.webView convertRect:keyboardEndFrame
                                 fromCoordinateSpace:screen.coordinateSpace];
    CGFloat relativeKeyboardY = CGRectGetMinY(keyboardFrame);

    // NOTE: We don't allow the frame height to be smaller than 0 or bigger than the superview.
    // If this happened we probably calculated something wrong,
    // in that case it is probably better to reset the height.
    if (relativeKeyboardY <= 0 || relativeKeyboardY > superviewFrameHeight) {
        return superviewFrameHeight;
    }
    return relativeKeyboardY;
}

- (void)resizeView:(NSNotification *)notification {
    CGRect frame = self.webView.frame;
    CGFloat frameHeight = [self calculateFrameHeight:notification];
    if (frame.size.height == frameHeight) {
        return;
    }
    frame.size.height = frameHeight;

    double duration =
        [[notification.userInfo valueForKey:UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    UIViewAnimationCurve curve =
        [[notification.userInfo valueForKey:UIKeyboardAnimationCurveUserInfoKey] integerValue];

    [UIView animateWithDuration:duration
                          delay:0
                        options:(UIViewAnimationOptions)curve << 16 | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
                       self.webView.frame = frame;
                     }
                     completion:nil];
}

#pragma mark KeyboardDisablesScrolling

// UIView's scrollView category is deprecated in cordova-ios 8
- (UIScrollView *)webViewScrollView {
    if ([self.webView isKindOfClass:[WKWebView class]]) {
        return ((WKWebView *)self.webView).scrollView;
    }
    return nil;
}

- (void)setKeyboardDisablesScrolling:(BOOL)keyboardDisablesScrolling {
    if (keyboardDisablesScrolling == _keyboardDisablesScrolling) {
        return;
    }

    // Do not assign scrollView.delegate: CDVViewController uses it for
    // built-in status-bar inset tracking on cordova-ios 8.
    [self webViewScrollView].scrollEnabled = !keyboardDisablesScrolling;

    _keyboardDisablesScrolling = keyboardDisablesScrolling;
}

#pragma mark Plugin Interface

- (void)keyboardShrinksView:(CDVInvokedUrlCommand *)command {
    if (command.arguments.count > 0) {
        id value = [command.arguments objectAtIndex:0];
        if (!([value isKindOfClass:[NSNumber class]])) {
            value = [NSNumber numberWithBool:NO];
        }

        self.keyboardShrinksView = [value boolValue];
    }

    CDVPluginResult *result = [CDVPluginResult resultWithStatus:CDVCommandStatus_OK
                                                  messageAsBool:self.keyboardShrinksView];
    [self.commandDelegate sendPluginResult:result callbackId:command.callbackId];
}

- (void)keyboardDisablesScrolling:(CDVInvokedUrlCommand *)command {
    BOOL disabled = self.keyboardDisablesScrolling;
    if (command.arguments.count > 0) {
        id value = [command.arguments objectAtIndex:0];
        if (!([value isKindOfClass:[NSNumber class]])) {
            value = [NSNumber numberWithBool:NO];
        }

        disabled = [value boolValue];
    }

    [self setKeyboardDisablesScrolling:disabled];

    CDVPluginResult *result = [CDVPluginResult resultWithStatus:CDVCommandStatus_OK
                                                  messageAsBool:self.keyboardDisablesScrolling];
    [self.commandDelegate sendPluginResult:result callbackId:command.callbackId];
}

- (void)hideFormAccessoryBar:(CDVInvokedUrlCommand *)command {
    BOOL hide = self.hideFormAccessoryBar;
    if (command.arguments.count > 0) {
        id value = [command.arguments objectAtIndex:0];
        if (!([value isKindOfClass:[NSNumber class]])) {
            value = [NSNumber numberWithBool:NO];
        }

        hide = [value boolValue];
    }

    [self setHideFormAccessoryBar:hide];

    CDVPluginResult *result = [CDVPluginResult resultWithStatus:CDVCommandStatus_OK
                                                  messageAsBool:self.hideFormAccessoryBar];
    [self.commandDelegate sendPluginResult:result callbackId:command.callbackId];
}

- (void)hide:(CDVInvokedUrlCommand *)command {
    [self.webView endEditing:YES];

    CDVPluginResult *result = [CDVPluginResult resultWithStatus:CDVCommandStatus_OK];
    [self.commandDelegate sendPluginResult:result callbackId:command.callbackId];
}

- (void)setKeyboardStyle:(CDVInvokedUrlCommand *)command {
    NSString *style = @"light";
    id value = [command argumentAtIndex:0];
    if ([value isKindOfClass:[NSString class]]) {
        style = (NSString *)value;
    }

    [self setKeyboardAppearanceForStyle:style];

    CDVPluginResult *result = [CDVPluginResult resultWithStatus:CDVCommandStatus_OK];
    [self.commandDelegate sendPluginResult:result callbackId:command.callbackId];
}

#pragma mark dealloc

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

@end
