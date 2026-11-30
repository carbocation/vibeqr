import Foundation

/// High-level payload presets for generating structured QR codes.
enum QRPayloadKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case textOrURL
    case wifi
    case contact
    case email
    case phoneOrSMS

    var id: String { rawValue }

    var title: String {
        switch self {
        case .textOrURL: "Link / Text"
        case .wifi: "Wi-Fi"
        case .contact: "Contact"
        case .email: "Email"
        case .phoneOrSMS: "Phone / SMS"
        }
    }

    var systemImage: String {
        switch self {
        case .textOrURL: "link"
        case .wifi: "wifi"
        case .contact: "person.crop.circle"
        case .email: "envelope"
        case .phoneOrSMS: "message"
        }
    }
}

enum WiFiEncryption: String, CaseIterable, Identifiable, Codable, Sendable {
    case wpa = "WPA"
    case wep = "WEP"
    case none = "nopass"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .wpa: "WPA / WPA2 / WPA3"
        case .wep: "WEP"
        case .none: "Open (No Password)"
        }
    }
}

enum PhoneActionMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case call
    case sms

    var id: String { rawValue }

    var title: String {
        switch self {
        case .call: "Call"
        case .sms: "SMS Message"
        }
    }
}

struct QRPayloadDraft: Equatable, Sendable {
    var kind: QRPayloadKind = .textOrURL

    // Link / Text
    var text: String = "https://github.com/carbocation/vibeqr"

    // Wi-Fi
    var wifiSSID: String = ""
    var wifiPassword: String = ""
    var wifiEncryption: WiFiEncryption = .wpa
    var wifiHidden: Bool = false

    // Contact (vCard 3.0)
    var contactFirstName: String = ""
    var contactLastName: String = ""
    var contactOrganization: String = ""
    var contactTitle: String = ""
    var contactPhone: String = ""
    var contactEmail: String = ""
    var contactWebsite: String = ""
    var contactNote: String = ""

    // Email
    var emailAddress: String = ""
    var emailSubject: String = ""
    var emailBody: String = ""

    // Phone / SMS
    var phoneMode: PhoneActionMode = .sms
    var phoneNumber: String = ""
    var smsBody: String = ""

    /// Builds the encoded string payload for the active kind.
    /// Returns an empty string when required fields are blank.
    var encodedString: String {
        switch kind {
        case .textOrURL:
            return text.trimmingCharacters(in: .newlines)

        case .wifi:
            let ssid = wifiSSID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !ssid.isEmpty else { return "" }
            var parts = [
                "T:\(wifiEncryption.rawValue)",
                "S:\(Self.escapeWiFi(ssid))"
            ]
            if wifiEncryption != .none {
                parts.append("P:\(Self.escapeWiFi(wifiPassword))")
            }
            if wifiHidden {
                parts.append("H:true")
            }
            return "WIFI:\(parts.joined(separator: ";"));;"

        case .contact:
            let first = contactFirstName.trimmingCharacters(in: .whitespacesAndNewlines)
            let last = contactLastName.trimmingCharacters(in: .whitespacesAndNewlines)
            let org = contactOrganization.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = contactTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let phone = contactPhone.trimmingCharacters(in: .whitespacesAndNewlines)
            let email = contactEmail.trimmingCharacters(in: .whitespacesAndNewlines)
            let website = contactWebsite.trimmingCharacters(in: .whitespacesAndNewlines)
            let note = contactNote.trimmingCharacters(in: .whitespacesAndNewlines)

            let fullName = [first, last].filter { !$0.isEmpty }.joined(separator: " ")
            guard !fullName.isEmpty || !org.isEmpty || !phone.isEmpty || !email.isEmpty else {
                return ""
            }

            var lines = [
                "BEGIN:VCARD",
                "VERSION:3.0",
                "N:\(Self.escapeVCard(last));\(Self.escapeVCard(first));;;",
                "FN:\(Self.escapeVCard(fullName.isEmpty ? org : fullName))"
            ]
            if !org.isEmpty { lines.append("ORG:\(Self.escapeVCard(org))") }
            if !title.isEmpty { lines.append("TITLE:\(Self.escapeVCard(title))") }
            if !phone.isEmpty { lines.append("TEL;TYPE=CELL:\(phone)") }
            if !email.isEmpty { lines.append("EMAIL:\(email)") }
            if !website.isEmpty { lines.append("URL:\(website)") }
            if !note.isEmpty { lines.append("NOTE:\(Self.escapeVCard(note))") }
            lines.append("END:VCARD")
            return lines.joined(separator: "\n")

        case .email:
            let to = emailAddress.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !to.isEmpty else { return "" }
            let subject = emailSubject.trimmingCharacters(in: .whitespacesAndNewlines)
            let body = emailBody.trimmingCharacters(in: .whitespacesAndNewlines)
            var queryItems: [String] = []
            if !subject.isEmpty {
                queryItems.append("subject=\(Self.percentEncodeQueryValue(subject))")
            }
            if !body.isEmpty {
                queryItems.append("body=\(Self.percentEncodeQueryValue(body))")
            }
            if queryItems.isEmpty {
                return "mailto:\(to)"
            }
            return "mailto:\(to)?\(queryItems.joined(separator: "&"))"

        case .phoneOrSMS:
            let digits = phoneNumber.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !digits.isEmpty else { return "" }
            switch phoneMode {
            case .call:
                return "tel:\(digits)"
            case .sms:
                let body = smsBody.trimmingCharacters(in: .whitespacesAndNewlines)
                if body.isEmpty {
                    return "SMSTO:\(digits):"
                }
                return "SMSTO:\(digits):\(body)"
            }
        }
    }

    var suggestedFileStem: String {
        let raw: String
        switch kind {
        case .textOrURL:
            if let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
               let host = url.host, !host.isEmpty {
                raw = host.replacingOccurrences(of: "www.", with: "")
            } else {
                raw = "vibeqr"
            }
        case .wifi:
            raw = wifiSSID.isEmpty ? "wifi" : "wifi-\(wifiSSID)"
        case .contact:
            let name = [contactFirstName, contactLastName].filter { !$0.isEmpty }.joined(separator: "-")
            raw = name.isEmpty ? "contact" : "contact-\(name)"
        case .email:
            raw = emailAddress.isEmpty ? "email" : "email-\(emailAddress)"
        case .phoneOrSMS:
            raw = phoneNumber.isEmpty ? "phone" : "\(phoneMode.rawValue)-\(phoneNumber)"
        }
        let cleaned = raw
            .lowercased()
            .map { ch -> Character in
                ch.isLetter || ch.isNumber || ch == "-" || ch == "_" ? ch : "-"
            }
        let collapsed = String(cleaned)
            .split(separator: "-")
            .joined(separator: "-")
        return collapsed.isEmpty ? "vibeqr" : String(collapsed.prefix(40))
    }

    /// Escapes special characters per ZXing / Apple Wi-Fi QR specification: `\`, `;`, `,`, `"`, `:`.
    static func escapeWiFi(_ value: String) -> String {
        var out = ""
        out.reserveCapacity(value.count)
        for ch in value {
            if ch == "\\" || ch == ";" || ch == "," || ch == "\"" || ch == ":" {
                out.append("\\")
            }
            out.append(ch)
        }
        return out
    }

    /// Escapes vCard 3.0 special characters: `\`, `;`, `,`, newlines.
    static func escapeVCard(_ value: String) -> String {
        var out = ""
        out.reserveCapacity(value.count)
        for ch in value {
            switch ch {
            case "\\": out.append("\\\\")
            case ";": out.append("\\;")
            case ",": out.append("\\,")
            case "\n": out.append("\\n")
            case "\r": break
            default: out.append(ch)
            }
        }
        return out
    }

    static func percentEncodeQueryValue(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=?+#")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
