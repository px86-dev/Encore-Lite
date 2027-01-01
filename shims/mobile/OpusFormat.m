// Opus packets say themselves how long they are, and iOS 17 takes a format that leaves the length of a packet open. Before that the decoder
// starts, but answers each packet with 'bada': Gemini Live and ChatGPT's voice were silent (issue 288, found by GP1250409). Voices are sent
// in packets of 20 ms, which is what the converter is told here.
#import <AVFAudio/AVFAudio.h>
#import <objc/runtime.h>

static AVAudioFormat *withPacketLength(AVAudioFormat *format) {
    const AudioStreamBasicDescription *given = format.streamDescription;
    if (!given || given->mFormatID != kAudioFormatOpus || given->mFramesPerPacket || given->mSampleRate <= 0) return format;
    AudioStreamBasicDescription description = *given;
    description.mFramesPerPacket = (UInt32)(description.mSampleRate / 50 + 0.5);
    AVAudioFormat *whole = format.channelLayout ? [[AVAudioFormat alloc] initWithStreamDescription:&description channelLayout:format.channelLayout]
                                                : [[AVAudioFormat alloc] initWithStreamDescription:&description];
    if (whole && format.magicCookie) whole.magicCookie = format.magicCookie;
    return whole ?: format;
}

// The converter refuses a buffer of another format than its own, so the buffers for the packets get the same one.
#define RETAINED __attribute__((ns_returns_retained))
#define CONSUMED __attribute__((ns_consumed))
typedef id RETAINED (*Create)(CONSUMED id, SEL, AVAudioFormat *, AVAudioFormat *);
typedef id RETAINED (*Sized)(CONSUMED id, SEL, AVAudioFormat *, AVAudioPacketCount, NSInteger);
typedef id RETAINED (*Unsized)(CONSUMED id, SEL, AVAudioFormat *, AVAudioPacketCount);
static Create originalCreate;
static Sized originalSized;
static Unsized originalUnsized;
static id RETAINED create(CONSUMED id self, SEL command, AVAudioFormat *from, AVAudioFormat *to) {
    return originalCreate(self, command, withPacketLength(from), to);
}
static id RETAINED createSized(CONSUMED id self, SEL command, AVAudioFormat *format, AVAudioPacketCount packets, NSInteger size) {
    return originalSized(self, command, withPacketLength(format), packets, size);
}
static id RETAINED createUnsized(CONSUMED id self, SEL command, AVAudioFormat *format, AVAudioPacketCount packets) {
    return originalUnsized(self, command, withPacketLength(format), packets);
}

static IMP replace(const char *name, SEL selector, IMP now) {
    Method method = class_getInstanceMethod(objc_getClass(name), selector);
    return method ? method_setImplementation(method, now) : NULL;
}
__attribute__((constructor)) static void install(void) {
    if (@available(iOS 17.0, *)) return;
    originalCreate = (Create)replace("AVAudioConverter", @selector(initFromFormat:toFormat:), (IMP)create);
    originalSized = (Sized)replace("AVAudioCompressedBuffer", @selector(initWithFormat:packetCapacity:maximumPacketSize:), (IMP)createSized);
    originalUnsized = (Unsized)replace("AVAudioCompressedBuffer", @selector(initWithFormat:packetCapacity:), (IMP)createUnsized);
}
