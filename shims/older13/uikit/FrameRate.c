// QuartzCore's exported default for CAFrameRateRange, absent from the iOS 13.1 runtime.
// Keep the exact C layout: three floats { minimum, maximum, preferred }, all zero.
typedef struct CAFrameRateRange {
    float minimum;
    float maximum;
    float preferred;
} CAFrameRateRange;

const CAFrameRateRange CAFrameRateRangeDefault = { 0.0f, 0.0f, 0.0f };

__attribute__((visibility("default")))
CAFrameRateRange CAFrameRateRangeMake(float minimum, float maximum, float preferred) {
    CAFrameRateRange range = { minimum, maximum, preferred };
    return range;
}

__attribute__((visibility("default")))
_Bool CAFrameRateRangeIsEqualToRange(CAFrameRateRange range, CAFrameRateRange other) {
    return range.minimum == other.minimum
        && range.maximum == other.maximum
        && range.preferred == other.preferred;
}
