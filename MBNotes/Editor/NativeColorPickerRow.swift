import NoteEngine
import SwiftUI
import UIKit

struct NativeColorPickerRow: View {
    var label = "Color"
    @Binding var color: String
    var onOpen: () -> Void = {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                        to: nil, from: nil, for: nil)
    }
    @State private var isPresented = false

    var body: some View {
        Button {
            onOpen()
            isPresented = true
        } label: {
            HStack {
                Text(label).foregroundStyle(.primary)
                Spacer()
                Circle().fill(Color(hex: color))
                    .frame(width: 28, height: 28)
                    .overlay { Circle().strokeBorder(.secondary, lineWidth: 1) }
            }.frame(minHeight: 44)
        }
        .accessibilityValue(color)
        .background {
            NativeColorPresentation(isPresented: $isPresented, color: $color)
                .frame(width: 0, height: 0)
        }
    }
}

/// Present Apple's color controller directly. A full-screen presentation avoids
/// the remote color panel's translated accessibility frames inside nested sheets.
private struct NativeColorPresentation: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    @Binding var color: String

    func makeUIViewController(context: Context) -> Presenter {
        Presenter()
    }

    func updateUIViewController(_ controller: Presenter, context: Context) {
        controller.onSelect = { color = $0 }
        controller.onFinish = { isPresented = false }
        controller.selectedColor = UIColor(Color(hex: color))
        controller.requested = isPresented
        controller.presentIfNeeded()
    }

    final class Presenter: UIViewController, UIColorPickerViewControllerDelegate {
        var onSelect: (String) -> Void = { _ in }
        var onFinish: () -> Void = {}
        var selectedColor: UIColor = .black
        var requested = false
        private weak var picker: UIColorPickerViewController?

        override func loadView() {
            view = UIView()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            presentIfNeeded()
        }

        func presentIfNeeded() {
            guard requested, picker == nil, viewIfLoaded?.window != nil,
                  !isBeingDismissed, presentedViewController == nil else { return }
            let controller = UIColorPickerViewController()
            controller.supportsAlpha = false
            controller.selectedColor = selectedColor
            controller.delegate = self
            controller.modalPresentationStyle = .fullScreen
            picker = controller
            present(controller, animated: true)
        }

        func colorPickerViewController(_ viewController: UIColorPickerViewController,
                                       didSelect color: UIColor, continuously: Bool) {
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return }
            onSelect(ColorSpec.hexString(r: red, g: green, b: blue))
        }

        func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
            requested = false
            onFinish()
            // UIKit dismisses the native picker when its own close button is used.
            // Retain the weak presentation reference until dismissal completes.
        }
    }
}
