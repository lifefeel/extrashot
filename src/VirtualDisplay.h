#import <Foundation/Foundation.h>

// Retain the returned object for as long as the virtual screen should exist.
NSObject * _Nullable ESCreateVirtualDisplay(unsigned width, unsigned height) NS_RETURNS_RETAINED;

// Changes only the built-in display, with a second active display required for disable.
BOOL ESSetPanelEnabled(unsigned panel, BOOL enabled);
