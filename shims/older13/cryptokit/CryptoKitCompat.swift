// P256.Signing.PublicKey.derRepresentation (iOS 14) on iOS 13.
// Module EncoreCryptoKit13, module-abi-name CryptoKit.
import CryptoKit
import Foundation

// X.509 SubjectPublicKeyInfo prefix for an uncompressed P-256 point:
// SEQUENCE { SEQUENCE { id-ecPublicKey, prime256v1 }, BIT STRING { 0x04 || X || Y } }
private let encoreP256SPKIPrefix: [UInt8] = [
    0x30, 0x59,
    0x30, 0x13,
    0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01,
    0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07,
    0x03, 0x42, 0x00
]

extension P256.Signing.PublicKey {
    public var encoreDERRepresentation: Data {
        @_silgen_name("$s9CryptoKit4P256O7SigningO9PublicKeyV17derRepresentation10Foundation4DataVvg")
        get {
            var data = Data(encoreP256SPKIPrefix)
            data.append(x963Representation)
            return data
        }
    }
}
