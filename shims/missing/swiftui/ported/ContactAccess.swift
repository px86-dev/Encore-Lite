// ContactsUI on 17. A system picker can give a user a choice of contacts,
// but cannot grant partial authorization. Do not request full access here.
import SwiftUI
import Contacts
import ContactsUI

private struct ContactChoice17: UIViewControllerRepresentable {
    let finish: ([String]) -> Void

    final class Coordinator: NSObject, CNContactPickerDelegate {
        var finish: (([String]) -> Void)?
        init(_ finish: @escaping ([String]) -> Void) { self.finish = finish }
        func complete(_ ids: [String]) {
            let callback = finish
            finish = nil
            callback?(CNContactStore.authorizationStatus(for: .contacts) == .authorized ? ids : [])
        }
        func contactPickerDidCancel(_ picker: CNContactPickerViewController) { complete([]) }
        func contactPicker(_ picker: CNContactPickerViewController, didSelect contacts: [CNContact]) {
            complete(contacts.map(\.identifier))
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(finish) }
    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let view = CNContactPickerViewController()
        view.delegate = context.coordinator
        return view
    }
    func updateUIViewController(_ controller: CNContactPickerViewController, context: Context) {}
}

private struct ContactPresentation17: ViewModifier {
    @Binding var presented: Bool
    private var result = SwiftUI.State<[String]?>(initialValue: nil)
    let completion: ([String]) -> Void
    init(presented: Binding<Bool>, completion: @escaping ([String]) -> Void) {
        _presented = presented
        self.completion = completion
    }
    func body(content: Content) -> some View {
        content.sheet(isPresented: $presented, onDismiss: {
            let ids = result.wrappedValue ?? []
            result.wrappedValue = nil
            completion(ids)
        }) {
            if CNContactStore.authorizationStatus(for: .contacts) == .authorized {
                ContactChoice17 { ids in
                    result.wrappedValue = ids
                    presented = false
                }
            } else {
                Color.clear.onAppear { presented = false }
            }
        }
    }
}

@MainActor @preconcurrency public struct ContactAccessButton: View, Sendable {
    public enum Caption: String, Sendable { case email, phone, defaultText }
    public struct Style: Sendable {
        public static let automatic = Style()
        fileprivate let spacing: CGFloat?
        fileprivate let width: CGFloat?
        fileprivate let tint: Color?
        public init(imageTrailingEdgePadding: CGFloat? = nil, imageWidth: CGFloat? = nil, imageColor: Color? = nil) {
            spacing = imageTrailingEdgePadding
            width = imageWidth
            tint = imageColor
        }
    }
    @Environment(\.contactStyle17) private var style
    @Environment(\.contactCaption17) private var caption
    private var showing = SwiftUI.State(initialValue: false)
    private let query: String
    private let excluded: Bool
    private let approval: (([String]) -> Void)?
    public init(queryString query: String, ignoredEmails: Set<String>? = nil, ignoredPhoneNumbers: Set<String>? = nil,
                approvalCallback: (([String]) -> Void)? = nil) {
        self.query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        approval = approvalCallback
        let digits = query.filter(\.isNumber)
        excluded = ignoredEmails?.contains(where: { $0.caseInsensitiveCompare(query) == .orderedSame }) == true ||
            (!digits.isEmpty && ignoredPhoneNumbers?.contains(where: { $0.filter(\.isNumber) == digits }) == true)
    }
    public var body: some View {
        if !excluded, !query.isEmpty, CNContactStore.authorizationStatus(for: .contacts) == .authorized {
            Button { showing.wrappedValue = true } label: {
                HStack(spacing: style.spacing) {
                    Image(systemName: caption == .email ? "envelope" : caption == .phone ? "phone" : "person.crop.circle.badge.plus")
                        .frame(width: style.width).foregroundColor(style.tint)
                    Text(verbatim: query)
                }
            }
            .modifier(ContactPresentation17(presented: showing.projectedValue) { ids in
                if !ids.isEmpty { approval?(ids) }
            })
        }
    }
}
private enum ContactStyle17: EnvironmentKey { static let defaultValue = ContactAccessButton.Style.automatic }
private enum ContactCaption17: EnvironmentKey { static let defaultValue = ContactAccessButton.Caption.defaultText }
private extension EnvironmentValues {
    var contactStyle17: ContactAccessButton.Style {
        get { self[ContactStyle17.self] }
        set { self[ContactStyle17.self] = newValue }
    }
    var contactCaption17: ContactAccessButton.Caption {
        get { self[ContactCaption17.self] }
        set { self[ContactCaption17.self] = newValue }
    }
}
extension View {
    @MainActor @preconcurrency public func contactAccessButtonStyle(_ style: ContactAccessButton.Style) -> some View {
        environment(\.contactStyle17, style)
    }
    @MainActor @preconcurrency public func contactAccessButtonCaption(_ caption: ContactAccessButton.Caption) -> some View {
        environment(\.contactCaption17, caption)
    }
    @MainActor @preconcurrency public func contactAccessPicker(isPresented: Binding<Bool>,
                                              completionHandler: @escaping ([String]) -> Void) -> some View {
        modifier(ContactPresentation17(presented: isPresented, completion: completionHandler))
    }
}
