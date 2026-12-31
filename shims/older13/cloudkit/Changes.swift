// CloudKit's iOS 15 change value types on iOS 13.
import CloudKit

extension CKDatabase {
    public enum DatabaseChange {
        public struct Modification {
            public let zoneID: CKRecordZone.ID

            public init(zoneID: CKRecordZone.ID) {
                self.zoneID = zoneID
            }
        }

        public struct Deletion {
            public let zoneID: CKRecordZone.ID

            public init(zoneID: CKRecordZone.ID) {
                self.zoneID = zoneID
            }
        }
    }

    public enum RecordZoneChange {
        public struct Modification {
            public let record: CKRecord

            public init(record: CKRecord) {
                self.record = record
            }
        }

        public struct Deletion {
            public let recordID: CKRecord.ID
            public let recordType: CKRecord.RecordType

            public init(recordID: CKRecord.ID, recordType: CKRecord.RecordType) {
                self.recordID = recordID
                self.recordType = recordType
            }
        }
    }
}
