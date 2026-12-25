// Accelerate's BNNSGraph (iOS 18), which runs compiled machine-learning models. It cannot be had on iOS 16, so nothing compiles here:
// the functions fail the way Apple documents, and an app goes on without the model. Shazam called address 0 when a song was
// to be recognized. It has a signature of its own to send without the model.
#include <stddef.h>
#include <stdint.h>

typedef struct { void *data; size_t size; } Handle;
#define EXPORT __attribute__((visibility("default")))
#define NOTHING(name) EXPORT Handle name(void) { return (Handle){0}; }
#define FAILS(name) EXPORT int name(void) { return -1; }
#define UNKNOWN(name) EXPORT size_t name(void) { return SIZE_MAX; }
#define ZERO(name) EXPORT size_t name(void) { return 0; }

// The SDK gives some of these a second version under the same name.
NOTHING(BNNSGraphCompileOptionsMakeDefault) NOTHING(BNNSGraphCompileFromFile) NOTHING(BNNSGraphCompileFromFile_v2)
NOTHING(BNNSGraphContextMake) NOTHING(BNNSGraphContextMakeStreaming) NOTHING(BNNSGraphContextMakeStreaming_v2)

FAILS(BNNSGraphGetInputNames) FAILS(BNNSGraphGetOutputNames) FAILS(BNNSGraphGetArgumentNames) FAILS(BNNSGraphGetFunctionNames)
FAILS(BNNSGraphGetArgumentIntents) FAILS(BNNSGraphGetArgumentInterleaveFactors) FAILS(BNNSGraphTensorFillStrides)
FAILS(BNNSGraphContextSetDynamicShapes) FAILS(BNNSGraphContextSetDynamicShapes_v2) FAILS(BNNSGraphContextSetBatchSize)
FAILS(BNNSGraphContextSetBatchSize_v2) FAILS(BNNSGraphContextSetArgumentType) FAILS(BNNSGraphContextSetStreamingAdvanceCount)
FAILS(BNNSGraphContextExecute) FAILS(BNNSGraphContextExecute_v2) FAILS(BNNSGraphContextGetTensor) FAILS(BNNSGraphContextGetTensor_v2)
FAILS(BNNSGraphContextSetWorkspaceAllocationCallback) FAILS(BNNSGraphContextSetOutputAllocationCallback)
FAILS(BNNSGraphContextSetMessageLogCallback) FAILS(BNNSGraphContextSetMessageLogMask) FAILS(BNNSGraphCompileOptionsGetOutputFD)

UNKNOWN(BNNSGraphGetArgumentPosition) UNKNOWN(BNNSGraphContextGetWorkspaceSize) UNKNOWN(BNNSGraphContextGetWorkspaceSize_v2)

ZERO(BNNSGraphGetInputCount) ZERO(BNNSGraphGetOutputCount) ZERO(BNNSGraphGetArgumentCount) ZERO(BNNSGraphGetFunctionCount)
ZERO(BNNSGraphCompileOptionsGetTargetSingleThread) ZERO(BNNSGraphCompileOptionsGetGenerateDebugInfo)
ZERO(BNNSGraphCompileOptionsGetOptimizationPreference) ZERO(BNNSGraphCompileOptionsGetOutputPath)
ZERO(BNNSGraphCompileOptionsDestroy) ZERO(BNNSGraphCompileOptionsSetTargetSingleThread) ZERO(BNNSGraphCompileOptionsSetGenerateDebugInfo)
ZERO(BNNSGraphCompileOptionsSetOptimizationPreference) ZERO(BNNSGraphCompileOptionsSetMessageLogCallback)
ZERO(BNNSGraphCompileOptionsSetMessageLogMask) ZERO(BNNSGraphCompileOptionsSetOutputPath) ZERO(BNNSGraphCompileOptionsSetOutputFD)
ZERO(BNNSGraphContextDestroy) ZERO(BNNSGraphContextDestroy_v2) ZERO(BNNSGraphContextEnableNanAndInfChecks)
