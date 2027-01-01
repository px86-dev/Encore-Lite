// On a phone (scripts/test_system_gaps.sh): what iOS 15 and 16 do differently, with the library whose path is given, or without it.
#import <AVFAudio/AVFAudio.h>
#import <CoreImage/CoreImage.h>
#import <ImageIO/ImageIO.h>
#import <dlfcn.h>

static int failed;
static void check(BOOL right, NSString *what) { printf("%s %s\n", right ? "ok  " : "FAIL", what.UTF8String); failed += !right; }

static AVAudioFormat *opus(double rate, UInt32 frames) {
    AudioStreamBasicDescription d = {.mFormatID = kAudioFormatOpus, .mSampleRate = rate, .mChannelsPerFrame = 1, .mFramesPerPacket = frames};
    return [[AVAudioFormat alloc] initWithStreamDescription:&d];
}
// A second of a tone, as Opus packets of 20 ms, read back through a format that does not say how long they are.
static void sound(double rate) {
    const UInt32 frames = rate / 50, count = 50;
    AVAudioFormat *plain = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:rate channels:1];
    AVAudioPCMBuffer *tone = [[AVAudioPCMBuffer alloc] initWithPCMFormat:plain frameCapacity:frames * count];
    tone.frameLength = frames * count;
    for (UInt32 i = 0; i < tone.frameLength; i++) tone.floatChannelData[0][i] = 0.5 * sin(2 * M_PI * 440 * i / rate);
    AVAudioConverter *encoder = [[AVAudioConverter alloc] initFromFormat:plain toFormat:opus(rate, frames)];
    AVAudioCompressedBuffer *packets = [[AVAudioCompressedBuffer alloc] initWithFormat:opus(rate, frames) packetCapacity:count maximumPacketSize:1500];
    __block BOOL given = NO; NSError *error = nil;
    [encoder convertToBuffer:packets error:&error withInputFromBlock:^AVAudioBuffer *(AVAudioPacketCount n, AVAudioConverterInputStatus *status) {
        *status = given ? AVAudioConverterInputStatus_EndOfStream : AVAudioConverterInputStatus_HaveData;
        if (given) return nil;
        given = YES; return tone;
    }];
    check(packets.packetCount > 40, [NSString stringWithFormat:@"%.0f Hz: %u packets made %@", rate, packets.packetCount, error ?: @""]);

    for (int open = 0; open < 2; open++) {
        AVAudioFormat *format = opus(rate, open ? 0 : frames);
        AVAudioCompressedBuffer *read = [[AVAudioCompressedBuffer alloc] initWithFormat:format packetCapacity:count maximumPacketSize:1500];
        read.packetCount = packets.packetCount; read.byteLength = packets.byteLength;
        memcpy(read.data, packets.data, packets.byteLength);
        memcpy(read.packetDescriptions, packets.packetDescriptions, packets.packetCount * sizeof(AudioStreamPacketDescription));
        AVAudioConverter *decoder = [[AVAudioConverter alloc] initFromFormat:format toFormat:plain];
        AVAudioPCMBuffer *heard = [[AVAudioPCMBuffer alloc] initWithPCMFormat:plain frameCapacity:frames * count];
        given = NO; error = nil;
        [decoder convertToBuffer:heard error:&error withInputFromBlock:^AVAudioBuffer *(AVAudioPacketCount n, AVAudioConverterInputStatus *status) {
            *status = given ? AVAudioConverterInputStatus_NoDataNow : AVAudioConverterInputStatus_HaveData;
            if (given) return nil;
            given = YES; return read;
        }];
        float peak = 0;
        for (UInt32 i = 0; i < heard.frameLength; i++) peak = fmaxf(peak, fabsf(heard.floatChannelData[0][i]));
        check(heard.frameLength > frames * 30 && peak > 0.3, [NSString stringWithFormat:@"%.0f Hz, packet length %s: %u frames, peak %.2f %@", rate, open ? "open" : "given", heard.frameLength, peak, error ? @(error.code) : @""]);
    }
}

static void picture(void) {
    CGMutableImageMetadataRef metadata = CGImageMetadataCreateMutable();
    CIImage *image = [CIImage imageWithColor:CIColor.redColor];
    NSDictionary *properties = @{(id)kCGImageAuxiliaryDataInfoMetadata: (__bridge id)metadata, @"Orientation": @1, @"list": @[@1, @2]};
    @try {
        CIImage *set = [image imageBySettingProperties:properties];
        check(CFEqual((__bridge CFTypeRef)set.properties[(id)kCGImageAuxiliaryDataInfoMetadata], metadata), @"metadata of a gain map is kept");
        check([set.properties[@"Orientation"] isEqual:@1] && [set.properties[@"list"] count] == 2, @"the other properties too");
        set = [image imageBySettingProperties:@{@"a": @"b"}];
        check([set.properties isEqual:@{@"a": @"b"}], @"ordinary properties");
        check([image imageBySettingProperties:@{}] != nil, @"none");
    } @catch (NSException *e) { check(NO, e.reason); }
    CFRelease(metadata);
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        if (argc > 1 && !dlopen(argv[1], RTLD_NOW | RTLD_GLOBAL)) { printf("FAIL %s\n", dlerror()); return 1; }
        picture(); sound(24000); sound(48000);
    }
    return failed;
}
