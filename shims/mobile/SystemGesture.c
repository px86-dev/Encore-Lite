// SwiftUI's own View.highPriorityGesture(_:including:), for shims/subviews/GesturePriority.swift, and View.drawingGroup(opaque:colorMode:), for
// shims/missing/swiftui/ShaderEffects.swift.
//
// EncoreApps16 exports its replacement under Apple's name, so a use of that name inside the library would find the
// replacement again: its result type would contain itself. compat_symbols.keep_system_names() renames the library's own
// uses, and here the new names lead to SwiftUI: a jump for the function, and for the description of its result type, which
// is reached through this library's __got, the right address in that slot. It has to be a weak symbol that others can see: the linker reads
// the address of any other from the code, past the slot. A conformance was then looked up in the placeholder and came out null (Waze on iOS 15).
#ifndef ENCORE_MODERN
#include <dlfcn.h>
#include <mach-o/getsect.h>
#include <mach/mach.h>
#include <mach/vm_map.h>
#include <stdint.h>

#define GESTURE "4ViewPAAE19highPriorityGesture_9includingQrqd___AA0F4MaskVtAA0F0Rd__lF"
#define GROUP "4ViewPAAE12drawingGroup6opaque9colorModeQrSb_AA014ColorRenderingH0OtF"
extern const struct mach_header_64 _mh_dylib_header;
#define SYSTEM(name, key) __attribute__((weak, visibility("default"))) const char encoreSystem##key##Type[16] __asm__("_$s7ENCOREU" name "QOMQ") = {1}; \
    __attribute__((visibility("hidden"))) const void *encoreSystem##key; \
    __asm__(".text\n.p2align 2\n.private_extern \"_$s7ENCOREU" name "\"\n\"_$s7ENCOREU" name "\":\n" \
            "adrp x16, _encoreSystem" #key "@PAGE\nldr x16, [x16, _encoreSystem" #key "@PAGEOFF]\nbr x16\n");
SYSTEM(GESTURE, Gesture)
SYSTEM(GROUP, Group)

// SwiftUI's own Binding.subscript(dynamicMember:), for shims/subviews/ModelBinding.swift.
__attribute__((visibility("hidden"))) const void *encoreSystemMemberAddress;
__asm__(".text\n.p2align 2\n.private_extern _encoreSystemMember\n_encoreSystemMember:\n"
        "adrp x16, _encoreSystemMemberAddress@PAGE\nldr x16, [x16, _encoreSystemMemberAddress@PAGEOFF]\nbr x16\n");

// SwiftUI's own Image(systemName:) and Image(systemName:variableValue:), for shims/mobile/SymbolImages.swift.
__attribute__((visibility("hidden"))) const void *encoreSystemImageAddress, *encoreSystemImageValueAddress;
#define JUMP(name, address) __asm__(".text\n.p2align 2\n.private_extern " #name "\n" #name ":\n" \
    "adrp x16, " #address "@PAGE\nldr x16, [x16, " #address "@PAGEOFF]\nbr x16\n")
JUMP(_encoreSystemImage, _encoreSystemImageAddress);
JUMP(_encoreSystemImageValue, _encoreSystemImageValueAddress);

__attribute__((constructor)) static void find(void) {
    void *swiftui = dlopen("/System/Library/Frameworks/SwiftUI.framework/SwiftUI", RTLD_LAZY);
    if (!swiftui) return;
    encoreSystemImageAddress = dlsym(swiftui, "$s7SwiftUI5ImageV10systemNameACSS_tcfC");
    encoreSystemImageValueAddress = dlsym(swiftui, "$s7SwiftUI5ImageV10systemName13variableValueACSS_SdSgtcfC");
    encoreSystemMemberAddress = dlsym(swiftui, "$s7SwiftUI7BindingV13dynamicMemberACyqd__Gs15WritableKeyPathCyxqd__G_tcluig");
    encoreSystemGesture = dlsym(swiftui, "$s7SwiftUI" GESTURE);
    encoreSystemGroup = dlsym(swiftui, "$s7SwiftUI" GROUP);
    const void *types[][2] = {{encoreSystemGestureType, dlsym(swiftui, "$s7SwiftUI" GESTURE "QOMQ")}, {encoreSystemGroupType, dlsym(swiftui, "$s7SwiftUI" GROUP "QOMQ")}};
    unsigned long size = 0;
    const void **slot = (const void **)getsectiondata(&_mh_dylib_header, "__DATA_CONST", "__got", &size);
    for (unsigned long i = 0; slot && i < size / sizeof *slot; i++) for (int k = 0; k < 2; k++) {
        if (slot[i] != types[k][0] || !types[k][1]) continue;
        vm_address_t page = (vm_address_t)&slot[i] & ~(vm_address_t)(vm_page_size - 1);
        if (vm_protect(mach_task_self(), page, vm_page_size, false, VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY)) return;
        slot[i] = types[k][1];
        vm_protect(mach_task_self(), page, vm_page_size, false, VM_PROT_READ);
        break;
    }
}
#endif
