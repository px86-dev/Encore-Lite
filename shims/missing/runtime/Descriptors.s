// Protocol requirement descriptors (Tq: method, Tl: associated type, Tn: associated conformance) for
// requirements that iOS 16's libswiftCore / libswift_Concurrency protocols do not have. Exported as
// absolute NULL, on purpose:
//  * a client's resilient witness table lists {requirement descriptor, witness}; the iOS 16 runtime skips an
//    entry whose descriptor is NULL, but aborts ("out-of-bounds requirement descriptor") on any non-NULL
//    address outside the protocol's own requirement array, so there is nothing else these can point at;
//  * shims/mobile/AssociatedWitness.c answers the NULL `Failure` associated type / conformance requests;
//  * ExecutorWitness.c recognizes the NULL enqueue(Job) / enqueue(ExecutorJob) entries.
// method KeyedDecodingContainerProtocol.decode(_:forKey:)
.globl _$ss30KeyedDecodingContainerProtocolP6decode_6forKeys6Int128VAFm_0G0QztKFTq
_$ss30KeyedDecodingContainerProtocolP6decode_6forKeys6Int128VAFm_0G0QztKFTq = 0
// method KeyedDecodingContainerProtocol.decode(_:forKey:)
.globl _$ss30KeyedDecodingContainerProtocolP6decode_6forKeys7UInt128VAFm_0G0QztKFTq
_$ss30KeyedDecodingContainerProtocolP6decode_6forKeys7UInt128VAFm_0G0QztKFTq = 0
// method KeyedDecodingContainerProtocol.decodeIfPresent(_:forKey:)
.globl _$ss30KeyedDecodingContainerProtocolP15decodeIfPresent_6forKeys6Int128VSgAFm_0I0QztKFTq
_$ss30KeyedDecodingContainerProtocolP15decodeIfPresent_6forKeys6Int128VSgAFm_0I0QztKFTq = 0
// method KeyedDecodingContainerProtocol.decodeIfPresent(_:forKey:)
.globl _$ss30KeyedDecodingContainerProtocolP15decodeIfPresent_6forKeys7UInt128VSgAFm_0I0QztKFTq
_$ss30KeyedDecodingContainerProtocolP15decodeIfPresent_6forKeys7UInt128VSgAFm_0I0QztKFTq = 0
// method KeyedEncodingContainerProtocol.encode(_:forKey:)
.globl _$ss30KeyedEncodingContainerProtocolP6encode_6forKeyys6Int128V_0G0QztKFTq
_$ss30KeyedEncodingContainerProtocolP6encode_6forKeyys6Int128V_0G0QztKFTq = 0
// method KeyedEncodingContainerProtocol.encode(_:forKey:)
.globl _$ss30KeyedEncodingContainerProtocolP6encode_6forKeyys7UInt128V_0G0QztKFTq
_$ss30KeyedEncodingContainerProtocolP6encode_6forKeyys7UInt128V_0G0QztKFTq = 0
// method KeyedEncodingContainerProtocol.encodeIfPresent(_:forKey:)
.globl _$ss30KeyedEncodingContainerProtocolP15encodeIfPresent_6forKeyys6Int128VSg_0I0QztKFTq
_$ss30KeyedEncodingContainerProtocolP15encodeIfPresent_6forKeyys6Int128VSg_0I0QztKFTq = 0
// method KeyedEncodingContainerProtocol.encodeIfPresent(_:forKey:)
.globl _$ss30KeyedEncodingContainerProtocolP15encodeIfPresent_6forKeyys7UInt128VSg_0I0QztKFTq
_$ss30KeyedEncodingContainerProtocolP15encodeIfPresent_6forKeyys7UInt128VSg_0I0QztKFTq = 0
// method SingleValueDecodingContainer.decode(_:)
.globl _$ss28SingleValueDecodingContainerP6decodeys6Int128VAEmKFTq
_$ss28SingleValueDecodingContainerP6decodeys6Int128VAEmKFTq = 0
// method SingleValueDecodingContainer.decode(_:)
.globl _$ss28SingleValueDecodingContainerP6decodeys7UInt128VAEmKFTq
_$ss28SingleValueDecodingContainerP6decodeys7UInt128VAEmKFTq = 0
// method SingleValueEncodingContainer.encode(_:)
.globl _$ss28SingleValueEncodingContainerP6encodeyys6Int128VKFTq
_$ss28SingleValueEncodingContainerP6encodeyys6Int128VKFTq = 0
// method SingleValueEncodingContainer.encode(_:)
.globl _$ss28SingleValueEncodingContainerP6encodeyys7UInt128VKFTq
_$ss28SingleValueEncodingContainerP6encodeyys7UInt128VKFTq = 0
// method UnkeyedDecodingContainer.decode(_:)
.globl _$ss24UnkeyedDecodingContainerP6decodeys6Int128VAEmKFTq
_$ss24UnkeyedDecodingContainerP6decodeys6Int128VAEmKFTq = 0
// method UnkeyedDecodingContainer.decode(_:)
.globl _$ss24UnkeyedDecodingContainerP6decodeys7UInt128VAEmKFTq
_$ss24UnkeyedDecodingContainerP6decodeys7UInt128VAEmKFTq = 0
// method UnkeyedDecodingContainer.decodeIfPresent(_:)
.globl _$ss24UnkeyedDecodingContainerP15decodeIfPresentys6Int128VSgAEmKFTq
_$ss24UnkeyedDecodingContainerP15decodeIfPresentys6Int128VSgAEmKFTq = 0
// method UnkeyedDecodingContainer.decodeIfPresent(_:)
.globl _$ss24UnkeyedDecodingContainerP15decodeIfPresentys7UInt128VSgAEmKFTq
_$ss24UnkeyedDecodingContainerP15decodeIfPresentys7UInt128VSgAEmKFTq = 0
// method UnkeyedEncodingContainer.encode(_:)
.globl _$ss24UnkeyedEncodingContainerP6encodeyys6Int128VKFTq
_$ss24UnkeyedEncodingContainerP6encodeyys6Int128VKFTq = 0
// method UnkeyedEncodingContainer.encode(_:)
.globl _$ss24UnkeyedEncodingContainerP6encodeyys7UInt128VKFTq
_$ss24UnkeyedEncodingContainerP6encodeyys7UInt128VKFTq = 0
// method UnkeyedEncodingContainer.encode<A>(contentsOf:)
.globl _$ss24UnkeyedEncodingContainerP6encode10contentsOfyqd___tKSTRd__s6Int128V7ElementRtd__lFTq
_$ss24UnkeyedEncodingContainerP6encode10contentsOfyqd___tKSTRd__s6Int128V7ElementRtd__lFTq = 0
// method UnkeyedEncodingContainer.encode<A>(contentsOf:)
.globl _$ss24UnkeyedEncodingContainerP6encode10contentsOfyqd___tKSTRd__s7UInt128V7ElementRtd__lFTq
_$ss24UnkeyedEncodingContainerP6encode10contentsOfyqd___tKSTRd__s7UInt128V7ElementRtd__lFTq = 0
// associated conformance AsyncIteratorProtocol.AsyncIteratorProtocol.Failure: Error
.globl _$sScI7FailureScI_s5ErrorTn
_$sScI7FailureScI_s5ErrorTn = 0
// associated type AsyncIteratorProtocol.Failure
.globl _$s7FailureScITl
_$s7FailureScITl = 0
// associated type AsyncSequence.Failure
.globl _$s7FailureSciTl
_$s7FailureSciTl = 0
// method AsyncIteratorProtocol.next(isolation:)
.globl _$sScI4next9isolation7ElementQzSgScA_pSgYi_tYa7FailureQzYKFTq
_$sScI4next9isolation7ElementQzSgScA_pSgYi_tYa7FailureQzYKFTq = 0
// method Executor.enqueue(_:)
.globl _$sScF7enqueueyys3JobVnFTq
_$sScF7enqueueyys3JobVnFTq = 0
// method Executor.enqueue(_:)
.globl _$sScF7enqueueyys11ExecutorJobVnFTq
_$sScF7enqueueyys11ExecutorJobVnFTq = 0
// method SerialExecutor.checkIsolated()
.globl _$sScf13checkIsolatedyyFTq
_$sScf13checkIsolatedyyFTq = 0
// method SerialExecutor.enqueue(_:)
.globl _$sScf7enqueueyys3JobVnFTq
_$sScf7enqueueyys3JobVnFTq = 0
// method SerialExecutor.enqueue(_:)
.globl _$sScf7enqueueyys11ExecutorJobVnFTq
_$sScf7enqueueyys11ExecutorJobVnFTq = 0
// method SerialExecutor.isSameExclusiveExecutionContext(other:)
.globl _$sScf31isSameExclusiveExecutionContext5otherSbx_tFTq
_$sScf31isSameExclusiveExecutionContext5otherSbx_tFTq = 0
// method SerialExecutor.isIsolatingCurrentContext()
.globl _$sScf25isIsolatingCurrentContextSbSgyFTq
_$sScf25isIsolatingCurrentContextSbSgyFTq = 0
