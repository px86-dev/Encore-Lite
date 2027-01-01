import SwiftUI
import Translation
import UIKit

// The factory and the SwiftUI overlay agree on Translation's resilient ABI.
// Never manufacture a system-service connection or transmit source text.
@_silgen_name("encore_translation_session17")
private func makeSession17(_ configuration: TranslationSession.Configuration) -> TranslationSession

private struct TranslationWork17: ViewModifier {
    let configuration: TranslationSession.Configuration?
    let action: (TranslationSession) async -> Void
    func body(content: Content) -> some View {
        content.task(id: configuration) {
            guard let configuration, !Task.isCancelled else { return }
            let session = makeSession17(configuration)
            await withTaskCancellationHandler(operation: { await action(session) },
                                              onCancel: { session.cancel() })
        }
    }
}

// Offer the normal selectable text menu. iOS decides whether to offer
// Translate, and users can review edits before returning a replacement.
private struct TranslationText17: UIViewRepresentable {
    @Binding var text: String
    let editable: Bool
    final class Coordinator: NSObject, UITextViewDelegate {
        let value: Binding<String>
        init(_ value: Binding<String>) { self.value = value }
        func textViewDidChange(_ textView: UITextView) { value.wrappedValue = textView.text }
    }
    func makeCoordinator() -> Coordinator { Coordinator($text) }
    func makeUIView(context: Context) -> UITextView {
        let field = UITextView()
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.isEditable = editable
        field.isSelectable = true
        field.delegate = context.coordinator
        field.text = text
        field.selectedRange = NSRange(location: 0, length: field.textStorage.length)
        return field
    }
    func updateUIView(_ field: UITextView, context: Context) {
        if field.text != text, field.markedTextRange == nil { field.text = text }
    }
}
private struct TranslationPanel17: View {
    @Binding var presented: Bool
    let original: String
    private var text: SwiftUI.State<String>
    let replacement: ((String) -> Void)?
    init(presented: Binding<Bool>, original: String, text: String, replacement: ((String) -> Void)?) {
        _presented = presented
        self.original = original
        self.text = SwiftUI.State(initialValue: text)
        self.replacement = replacement
    }
    var body: some View {
        let bodyView = VStack {
            HStack {
                Button(role: .cancel) { presented = false } label: { Image(systemName: "xmark.circle") }
                Spacer()
                if let replacement {
                    Button { presented = false; replacement(text.wrappedValue) } label: { Image(systemName: "checkmark.circle.fill") }
                        .disabled(text.wrappedValue == original || text.wrappedValue.isEmpty)
                }
            }.font(.title2)
            TranslationText17(text: text.projectedValue, editable: replacement != nil)
        }.padding()
        #if !ENCORE_IOS15
        bodyView.presentationDetents([.medium, .large])
        #else
        bodyView
        #endif
    }
}

extension View {
    nonisolated public func translationTask(_ configuration: TranslationSession.Configuration?,
                                action: @escaping (TranslationSession) async -> Void) -> some View {
        modifier(TranslationWork17(configuration: configuration, action: action))
    }
    nonisolated public func translationTask(source: Locale.Language? = nil, target: Locale.Language? = nil,
                                            action: @escaping (TranslationSession) async -> Void) -> some View {
        modifier(TranslationWork17(configuration: .init(source: source, target: target), action: action))
    }
    nonisolated public func translationTask(source: Locale.Language? = nil, target: Locale.Language? = nil,
                                            preferredStrategy: TranslationSession.Strategy,
                                            action: @escaping (TranslationSession) async -> Void) -> some View {
        modifier(TranslationWork17(configuration: .init(source: source, target: target, preferredStrategy: preferredStrategy), action: action))
    }
    nonisolated public func translationPresentation(isPresented: Binding<Bool>, text: String,
                                                    attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds), arrowEdge: Edge = .top,
                                                    replacementAction: ((String) -> Void)? = nil) -> some View {
        popover(isPresented: isPresented, attachmentAnchor: attachmentAnchor, arrowEdge: arrowEdge) {
            TranslationPanel17(presented: isPresented, original: text, text: text, replacement: replacementAction)
        }
    }
}
