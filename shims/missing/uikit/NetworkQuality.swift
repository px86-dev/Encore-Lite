// How good a connection is, which iOS measures from version 26 on (CLEAR's widget). Nobody knows it here. Module Network (module-abi-name).
import NetworkStub

extension NWPath {
    public enum LinkQuality: Hashable, Sendable { case unknown, minimal, moderate, good }
    public var linkQuality: LinkQuality { .unknown }
}
