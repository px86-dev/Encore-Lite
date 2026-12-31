// File importing and moving built on iOS 13's document picker.
import EncoreTypes13
import Foundation
import SwiftUI
import UIKit

private enum EncoreDocumentPickerMode {
    case open(types: [String], allowsMultipleSelection: Bool)
    case move(urls: [URL])
}

private struct EncoreDocumentPicker: UIViewControllerRepresentable {
    let mode: EncoreDocumentPickerMode
    let isPresented: Binding<Bool>
    let onCompletion: (Result<[URL], Error>) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(isPresented: isPresented, onCompletion: onCompletion)
    }

    func makeUIViewController(context: Context) -> UIViewController {
        switch mode {
        case .open(let types, let allowsMultipleSelection):
            let picker = UIDocumentPickerViewController(documentTypes: types, in: .open)
            picker.allowsMultipleSelection = allowsMultipleSelection
            picker.delegate = context.coordinator
            return picker
        case .move(let urls):
            guard !urls.isEmpty, urls.allSatisfy({ $0.isFileURL }) else {
                context.coordinator.rejectInput()
                return UIViewController()
            }
            let picker = UIDocumentPickerViewController(urls: urls, in: .moveToService)
            picker.delegate = context.coordinator
            return picker
        }
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        context.coordinator.update(isPresented: isPresented, onCompletion: onCompletion)
    }

    @MainActor
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private var isPresented: Binding<Bool>
        private var onCompletion: ((Result<[URL], Error>) -> Void)?
        private var finished = false

        init(isPresented: Binding<Bool>, onCompletion: @escaping (Result<[URL], Error>) -> Void) {
            self.isPresented = isPresented
            self.onCompletion = onCompletion
        }

        func update(isPresented: Binding<Bool>, onCompletion: @escaping (Result<[URL], Error>) -> Void) {
            self.isPresented = isPresented
            if self.onCompletion != nil {
                self.onCompletion = onCompletion
            }
        }

        func rejectInput() {
            DispatchQueue.main.async { [weak self] in
                self?.finish(.failure(CocoaError(.fileNoSuchFile)))
            }
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard !finished else { return }
            guard !urls.isEmpty, urls.allSatisfy({ $0.isFileURL }) else {
                finish(.failure(CocoaError(.fileNoSuchFile)))
                return
            }
            finish(.success(urls))
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            finish(nil)
        }

        private func finish(_ result: Result<[URL], Error>?) {
            guard !finished else { return }
            finished = true
            let completion = onCompletion
            onCompletion = nil
            isPresented.wrappedValue = false
            if let result {
                completion?(result)
            }
        }
    }
}

extension View {
    nonisolated fileprivate func encoreDocumentPicker(
        mode: EncoreDocumentPickerMode,
        isPresented: Binding<Bool>,
        onCompletion: @escaping (Result<[URL], Error>) -> Void
    ) -> some View {
        sheet(isPresented: isPresented) {
            EncoreDocumentPicker(mode: mode, isPresented: isPresented, onCompletion: onCompletion)
        }
    }

    @preconcurrency nonisolated public func fileImporter(
        isPresented: Binding<Bool>,
        allowedContentTypes: [EncoreTypes13.UTType],
        allowsMultipleSelection: Bool,
        onCompletion: @escaping (Result<[URL], Error>) -> Void
    ) -> some View {
        encoreDocumentPicker(
            mode: .open(
                types: allowedContentTypes.map { $0.identifier },
                allowsMultipleSelection: allowsMultipleSelection
            ),
            isPresented: isPresented,
            onCompletion: onCompletion
        )
    }

    @preconcurrency nonisolated public func fileMover(
        isPresented: Binding<Bool>,
        file: URL?,
        onCompletion: @escaping (Result<URL, Error>) -> Void
    ) -> some View {
        encoreDocumentPicker(
            mode: .move(urls: file.map { [$0] } ?? []),
            isPresented: isPresented
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    onCompletion(.success(url))
                } else {
                    onCompletion(.failure(CocoaError(.fileNoSuchFile)))
                }
            case .failure(let error):
                onCompletion(.failure(error))
            }
        }
    }

    @preconcurrency nonisolated public func fileMover<C>(
        isPresented: Binding<Bool>,
        files: C,
        onCompletion: @escaping (Result<[URL], Error>) -> Void
    ) -> some View where C : Collection, C.Element == URL {
        encoreDocumentPicker(
            mode: .move(urls: Array(files)),
            isPresented: isPresented,
            onCompletion: onCompletion
        )
    }
}
