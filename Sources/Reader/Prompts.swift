import AppKit

enum TextPrompt {
    static func ask(title: String, message: String? = nil, initial: String = "", confirm: String = "Save") -> String? {
        let alert = NSAlert()
        alert.messageText = title
        if let message { alert.informativeText = message }
        alert.addButton(withTitle: confirm)
        alert.addButton(withTitle: "Cancel")

        let scrollView = NSTextView.scrollableTextView()
        scrollView.frame = NSRect(x: 0, y: 0, width: 340, height: 110)
        scrollView.borderType = .bezelBorder
        let textView = scrollView.documentView as? NSTextView
        textView?.string = initial
        textView?.font = .systemFont(ofSize: NSFont.systemFontSize)
        textView?.isRichText = false
        textView?.allowsUndo = true
        alert.accessoryView = scrollView
        alert.window.initialFirstResponder = textView

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return textView?.string ?? ""
    }
}

enum NumberPrompt {
    static func ask(title: String, message: String, initial: Int, range: ClosedRange<Int>, confirm: String) -> Int? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: confirm)
        alert.addButton(withTitle: "Cancel")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        field.stringValue = "\(initial)"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        guard alert.runModal() == .alertFirstButtonReturn,
              let value = Int(field.stringValue.trimmingCharacters(in: .whitespaces)) else { return nil }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

enum PasswordPrompt {
    static func askForNewPassword() -> String? {
        var problem: String?

        while true {
            let alert = NSAlert()
            alert.messageText = "Set Password"
            alert.informativeText = problem
                ?? "Anyone opening this PDF will need the password. Save the document to apply it. If you forget the password, the PDF can’t be opened."
            alert.addButton(withTitle: "Set Password")
            alert.addButton(withTitle: "Cancel")

            let password = NSSecureTextField(frame: NSRect(x: 0, y: 30, width: 240, height: 24))
            password.placeholderString = "Password"
            let confirmation = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
            confirmation.placeholderString = "Verify password"
            let stack = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 54))
            stack.addSubview(password)
            stack.addSubview(confirmation)
            password.nextKeyView = confirmation
            alert.accessoryView = stack
            alert.window.initialFirstResponder = password

            guard alert.runModal() == .alertFirstButtonReturn else { return nil }

            if password.stringValue.isEmpty {
                problem = "Enter a password."
            } else if password.stringValue != confirmation.stringValue {
                problem = "The passwords don’t match. Try again."
            } else {
                return password.stringValue
            }
        }
    }
}
