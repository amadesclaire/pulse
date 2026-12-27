#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdint.h>

int32_t pulse_metal_is_available(void) {
    @autoreleasepool {
        id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
        return dev != nil ? 1 : 0;
    }
}
