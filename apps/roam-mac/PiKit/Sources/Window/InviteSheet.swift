import SwiftUI

extension EnvironmentValues {
	@Entry var joinPi: Binding<DirectSource?>?
}

struct InviteSheet: View {
	let source: DirectSource
	var redeem: (DirectInvite, String) async -> DirectInvite.Result = { await $0.join(name: $1) }
	let joined: (Pi.ID, String) -> Void
	@Environment(\.dismiss) private var dismiss
	@Environment(\.refreshPis) private var refreshPis
	@State private var link = ""
	@State private var nickname = ""
	@State private var name = ""
	@State private var busy = false
	@State private var problem: String?

	private var invite: DirectInvite? { DirectInvite(link) }
	private var person: String? {
		let text = name.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !text.isEmpty, text.utf16.count <= 200, !text.contains("://") else { return nil }
		return text
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 12) {
			Text("Join by Invitation", bundle: .module).font(.headline)
			Text(
				"Join as a new person. Your name is visible to others. The Pi nickname stays on this Mac.",
				bundle: .module)
			SecureField(String(localized: "HTTPS invitation link", bundle: .module), text: $link)
			if let invite {
				Text(verbatim: invite.origin.absoluteString).font(.callout).textSelection(.enabled)
			} else if !link.isEmpty {
				Text("Use a workspace invitation, not a device sign-in link.", bundle: .module)
			}
			TextField(String(localized: "Your name", bundle: .module), text: $name)
			TextField(String(localized: "Pi nickname (optional)", bundle: .module), text: $nickname)
			if let problem { Text(verbatim: problem) }
			HStack {
				if busy { ProgressView().controlSize(.small) }
				Spacer()
				Button(String(localized: "Cancel", bundle: .module)) { dismiss() }.keyboardShortcut(.cancelAction)
				Button(String(localized: "Join", bundle: .module)) {
					// Return can retain the action from the first enabled render. Read live state here.
					guard !busy, let invite, let person else { return }
					guard source.canAdd(invite.origin, name: nickname) else {
						problem = String(
							localized: "Use a nickname of up to 60 characters without a link.", bundle: .module)
						return
					}
					busy = true
					problem = nil
					Task { await join(invite, as: person) }
				}
				.keyboardShortcut(.defaultAction)
				.disabled(invite == nil || person == nil)
			}
		}
		.disabled(busy)
		.interactiveDismissDisabled(busy)
		.frame(width: 400).padding(24)
	}

	private func join(_ invite: DirectInvite, as person: String) async {
		defer { busy = false }
		switch await redeem(invite, person) {
		case .joined(let route, _):
			let id = Pi.ID.direct(origin: invite.origin)
			let label = nickname.isEmpty ? source.registration(id)?.name ?? "" : nickname
			_ = source.add(invite.origin.absoluteString, name: label)
			refreshPis()
			dismiss()
			joined(id, route)
		case .signedIn:
			problem = String(
				localized:
					"Already signed in to this Pi. Use the new person’s own Mac or profile. The invitation was not used.",
				bundle: .module)
		case .busy:
			problem = String(localized: "Finish the other sign-in to this Pi first.", bundle: .module)
		case .refused:
			problem = String(localized: "This invitation was refused. Ask the sender for a new link.", bundle: .module)
		case .failed:
			problem = String(
				localized:
					"Couldn’t confirm the invitation. Check your connection and ask the sender before trying again.",
				bundle: .module)
		}
	}
}
