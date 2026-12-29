// Registration and device-link dialogs for a direct Pi.
import AppKit

extension DirectSource {
	static func dialog(origin: URL? = nil, label: String = "") -> (
		alert: NSAlert, address: NSTextField, name: NSTextField
	) {
		let alert = NSAlert()
		if origin != nil {
			alert.messageText = String(localized: "Edit Direct Pi", bundle: .module)
			alert.informativeText = String(
				localized:
					"Changing the HTTPS address uses that server’s own sign-in. Your previous sign-in stays on this Mac.",
				bundle: .module)
		} else {
			alert.messageText = String(localized: "Add Pi by URL", bundle: .module)
			alert.informativeText = String(
				localized:
					"Enter a trusted Pi’s HTTPS address only. For a workspace invite, choose Join by Invitation instead.",
				bundle: .module)
		}
		let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 380, height: 24))
		field.placeholderString = "https://pi.example.com"
		let name = NSTextField(frame: field.frame)
		name.placeholderString = String(localized: "Name (optional)", bundle: .module)
		field.usesSingleLineMode = true
		field.stringValue = origin?.absoluteString ?? ""
		field.setAccessibilityLabel(String(localized: "HTTPS address", bundle: .module))
		name.usesSingleLineMode = true
		name.stringValue = label
		name.setAccessibilityLabel(name.placeholderString)
		let fields = NSStackView(views: [field, name])
		fields.orientation = .vertical
		fields.alignment = .leading
		field.widthAnchor.constraint(equalTo: fields.widthAnchor).isActive = true
		name.widthAnchor.constraint(equalTo: fields.widthAnchor).isActive = true
		// NSAlert uses the stack’s fitting size, not its initial frame, when both inputs are empty.
		fields.widthAnchor.constraint(equalToConstant: 380).isActive = true
		fields.frame.size = fields.fittingSize
		alert.accessoryView = fields
		alert.window.initialFirstResponder = field
		alert.addButton(
			withTitle: origin == nil
				? String(localized: "Connect", bundle: .module) : String(localized: "Save", bundle: .module))
		alert.addButton(withTitle: String(localized: "Cancel", bundle: .module))
		if origin != nil { alert.addButton(withTitle: String(localized: "Remove from Switcher…", bundle: .module)) }
		return (alert, field, name)
	}

	func edit(_ id: Pi.ID? = nil) -> Pi.ID? {
		let entry = id.flatMap(registration)
		guard id == nil || entry != nil else { return nil }
		let (alert, field, name) = Self.dialog(origin: entry?.origin, label: entry?.name ?? "")
		while true {
			switch alert.runModal() {
			case .alertFirstButtonReturn:
				if let saved = add(field.stringValue, name: name.stringValue, replacing: id) { return saved }
				alert.informativeText = String(
					localized: "Use a unique HTTPS address without a path or token and a name of up to 60 characters.",
					bundle: .module)
			case .alertThirdButtonReturn:
				guard let id else { return nil }
				let confirm = NSAlert()
				let host = id.name
				confirm.messageText = String(localized: "Remove \(host) from the switcher?", bundle: .module)
				confirm.informativeText = String(
					localized: "Open windows and your saved sign-in are unchanged. Sign out in Pi to end the session.",
					bundle: .module)
				confirm.addButton(withTitle: String(localized: "Cancel", bundle: .module))
				confirm.addButton(withTitle: String(localized: "Remove", bundle: .module))
				if confirm.runModal() == .alertSecondButtonReturn { remove(id) }
				return nil
			default: return nil
			}
		}
	}
}

extension DirectConnection {
	@MainActor func requestDeviceLink(in dialogs: PageDialogs) async throws -> URL {
		let alert = NSAlert()
		alert.messageText = String(localized: "Sign in to Pi", bundle: .module)
		let host = address.absoluteString
		alert.informativeText = String(
			localized: "Paste a one-time device link for \(host). This signs you in as the person who created it.",
			bundle: .module)
		let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 380, height: 24))
		field.setAccessibilityLabel(String(localized: "One-time device link", bundle: .module))
		alert.accessoryView = field
		alert.window.initialFirstResponder = field
		alert.addButton(withTitle: String(localized: "Sign In", bundle: .module))
		alert.addButton(withTitle: String(localized: "Cancel", bundle: .module))
		defer { field.stringValue = "" }
		while await dialogs.sheet(alert) == .alertFirstButtonReturn {
			guard dialogs.window != nil, !Task.isCancelled else { throw CancellationError() }
			if let link = deviceLink(field.stringValue) { return link }
			field.stringValue = ""
			alert.informativeText = String(
				localized:
					"Use a device link from \(host). For a new person, cancel and choose Join by Invitation in the switcher.",
				bundle: .module)
		}
		throw CancellationError()
	}
}
