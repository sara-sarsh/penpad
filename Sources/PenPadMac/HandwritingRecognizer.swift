import Foundation
import CoreGraphics
import ImageIO
import Vision

enum ScribbleScript: String, Decodable {
    case fa
    case en
    case auto
}

struct ScribblePayload: Decodable {
    let script: String
    let w: Double
    let h: Double
    let strokes: [[[Double]]]

    var parsedScript: ScribbleScript {
        return ScribbleScript(rawValue: script.lowercased()) ?? .fa
    }
}

struct ScribbleResult {
    let text: String
    let raw: String
    let elapsedMs: Int
    let engine: String
}

enum PersianTextNormalizer {
    private static let arabicToPersianDigits: [Character: Character] = [
        "٠": "۰", "١": "۱", "٢": "۲", "٣": "۳", "٤": "۴",
        "٥": "۵", "٦": "۶", "٧": "۷", "٨": "۸", "٩": "۹"
    ]

    // Conservative high-precision fixes for Persian letters absent in Arabic OCR (پ چ ژ گ)
    // and frequent ZWNJ forms. Applied only to exact whitespace-delimited words.
    private static let wordCorrections: [String: String] = [
        "ميشه": "میشه",
        "ميشود": "می‌شود",
        "مي‌شود": "می‌شود",
        "می‌شود": "می‌شود",
        "میشود": "می‌شود",
        "ميخوام": "می‌خوام",
        "میخوام": "می‌خوام",
        "ميخواهم": "می‌خواهم",
        "میخواهم": "می‌خواهم",
        "ميتونم": "می‌تونم",
        "میتونم": "می‌تونم",
        "ميتوانم": "می‌توانم",
        "میدونم": "می‌دونم",
        "ميدونم": "می‌دونم",
        "ميکنم": "می‌کنم",
        "میکنم": "می‌کنم",
        "ميكنم": "می‌کنم",
        "جطور": "چطور",
        "جرا": "چرا",
        "جي": "چی",
        "جيز": "چیز",
        "جيزي": "چیزی",
        "جين": "چین",
        "جيني": "چینی",
        "كفتم": "گفتم",
        "كفت": "گفت",
        "كفتي": "گفتی",
        "كفتید": "گفتید",
        "كزارش": "گزارش",
        "كيت": "گیت",
        "كیت": "گیت",
        "بروره": "پروژه",
        "پروره": "پروژه",
        "بروزه": "پروژه",
        "بنجره": "پنجره",
        "بولي": "پولی",
        "بیام": "پیام",
        "بيام": "پیام",
        "بیدا": "پیدا",
        "بیشتر": "بیشتر",
        "بيش": "پیش",
        "بیس": "پس",
        "بیان": "بیان",
        "بشتيباني": "پشتیبانی",
        "بشتیبانی": "پشتیبانی",
        "فارسى": "فارسی",
        "انكليسي": "انگلیسی",
        "انگليسي": "انگلیسی",
        "كوشي": "گوشی",
        "كوشی": "گوشی",
        "كرد": "کرد",
        "كردم": "کردم",
        "كار": "کار",
        "كجا": "کجا",
        "كدام": "کدام",
        "كلمه": "کلمه",
        "برنامه": "برنامه",
        "روز": "روز",
        "رمان": "زمان",
        "رندگي": "زندگی",
        "رندگی": "زندگی",
        "رارد": "زرد",
        "روان": "روان",
        "ديكه": "دیگه",
        "ديگه": "دیگه"
    ]

    static func containsPersianOrArabic(_ s: String) -> Bool {
        for scalar in s.unicodeScalars {
            if (0x0600...0x06FF).contains(scalar.value) || (0xFB50...0xFDFF).contains(scalar.value) {
                return true
            }
        }
        return false
    }

    static func normalize(_ input: String, script: ScribbleScript) -> String {
        var out = String()
        out.reserveCapacity(input.count)

        let shouldNormalizePersian = (script == .fa) || (script == .auto && containsPersianOrArabic(input))

        for ch in input {
            if shouldNormalizePersian {
                switch ch {
                case "\u{064A}", "\u{0649}": // ي , ى -> ی
                    out.append("\u{06CC}")
                case "\u{0643}": // ك -> ک
                    out.append("\u{06A9}")
                case "\u{0629}": // ة -> ه
                    out.append("\u{0647}")
                case "\u{06C0}": // ۀ -> ه‌
                    out.append("ه")
                default:
                    if let faDigit = arabicToPersianDigits[ch] {
                        out.append(faDigit)
                    } else {
                        out.append(ch)
                    }
                }
            } else {
                out.append(ch)
            }
        }

        // Collapse whitespace and trim
        let rawTokens = out.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
        if !shouldNormalizePersian {
            return rawTokens.map(String.init).joined(separator: " ")
        }

        let fixedTokens: [String] = rawTokens.map { sub in
            let token = String(sub)
            // Preserve leading/trailing punctuation cleanly
            let punctSet = CharacterSet(charactersIn: ".,!?;:،؛؟()[]\"'«»")
            var start = token.startIndex
            var end = token.endIndex
            while start < end, let scalar = token[start].unicodeScalars.first, punctSet.contains(scalar) {
                start = token.index(after: start)
            }
            while end > start {
                let prev = token.index(before: end)
                if let scalar = token[prev].unicodeScalars.first, punctSet.contains(scalar) {
                    end = prev
                } else {
                    break
                }
            }
            let core = String(token[start..<end])
            let prefix = String(token[..<start])
            let suffix = String(token[end...])
            if let replacement = wordCorrections[core] {
                return prefix + replacement + suffix
            }
            return token
        }

        return fixedTokens.joined(separator: " ")
    }
}

final class HandwritingRecognizer {
    private let queue = DispatchQueue(label: "com.sara.penpad.scribble", qos: .userInitiated)
    private let stateLock = NSLock()
    private var didWarmUp = false

    func warmUp() {
        stateLock.lock()
        if didWarmUp {
            stateLock.unlock()
            return
        }
        didWarmUp = true
        stateLock.unlock()

        queue.async {
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(
                data: nil,
                width: 64,
                height: 64,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }
            ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
            guard let cgImg = ctx.makeImage() else { return }
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.recognitionLanguages = ["ar-SA", "en-US"]
            req.usesLanguageCorrection = false
            let handler = VNImageRequestHandler(cgImage: cgImg, options: [:])
            try? handler.perform([req])
        }
    }

    static func renderStrokesToCGImage(_ payload: ScribblePayload) -> CGImage? {
        let scaleW = max(payload.w, 1.0)
        let scaleH = max(payload.h, 1.0)

        var pixelStrokes: [[CGPoint]] = []
        var minX = CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude

        for stroke in payload.strokes {
            var pts: [CGPoint] = []
            pts.reserveCapacity(stroke.count)
            for pair in stroke where pair.count >= 2 {
                let x = CGFloat(pair[0] * scaleW)
                let y = CGFloat(pair[1] * scaleH)
                guard x.isFinite && y.isFinite else { continue }
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = max(maxY, y)
                pts.append(CGPoint(x: x, y: y))
            }
            if !pts.isEmpty {
                pixelStrokes.append(pts)
            }
        }

        guard !pixelStrokes.isEmpty, minX.isFinite, minY.isFinite else {
            return nil
        }

        let rawW = max(maxX - minX, 24.0)
        let rawH = max(maxY - minY, 24.0)

        // Fit handwriting cleanly inside ~960x320 with generous 64px white margin
        let maxContentW: CGFloat = 960.0
        let maxContentH: CGFloat = 320.0
        let pad: CGFloat = 64.0
        let fitScale = min(maxContentW / rawW, maxContentH / rawH, 2.5)

        let contentW = rawW * fitScale
        let contentH = rawH * fitScale
        let canvasW = Int(max(ceil(contentW + pad * 2), 320.0))
        let canvasH = Int(max(ceil(contentH + pad * 2), 180.0))

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: canvasW,
            height: canvasH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        // Pure white background + pure black crisp ink (optimal for Vision OCR)
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: canvasW, height: canvasH))

        let offsetX = (CGFloat(canvasW) - contentW) * 0.5
        let offsetY = (CGFloat(canvasH) - contentH) * 0.5

        // Flip Y into top-left visual orientation for CGContext (bottom-left origin)
        func toCanvas(_ p: CGPoint) -> CGPoint {
            let x = offsetX + (p.x - minX) * fitScale
            let yTop = offsetY + (p.y - minY) * fitScale
            return CGPoint(x: x, y: CGFloat(canvasH) - yTop)
        }

        let strokeWidth = max(4.5, min(9.5, contentH * 0.045))
        ctx.setStrokeColor(red: 0, green: 0, blue: 0, alpha: 1)
        ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        ctx.setLineWidth(strokeWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setShouldAntialias(true)

        for pts in pixelStrokes {
            if pts.count == 1 {
                let c = toCanvas(pts[0])
                let r = strokeWidth * 0.78
                ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
                continue
            }

            // Short strokes (such as Persian dots drawn with a tiny flick) -> bold dot
            var length: CGFloat = 0
            for i in 1..<pts.count {
                length += hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y) * fitScale
            }
            if length < 5.0 {
                let c = toCanvas(pts[0])
                let r = strokeWidth * 0.78
                ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
                continue
            }

            let mapped = pts.map(toCanvas)
            ctx.beginPath()
            ctx.move(to: mapped[0])
            if mapped.count == 2 {
                ctx.addLine(to: mapped[1])
            } else {
                for i in 1..<(mapped.count - 1) {
                    let mid = CGPoint(
                        x: (mapped[i].x + mapped[i + 1].x) * 0.5,
                        y: (mapped[i].y + mapped[i + 1].y) * 0.5
                    )
                    ctx.addQuadCurve(to: mid, control: mapped[i])
                }
                ctx.addLine(to: mapped[mapped.count - 1])
            }
            ctx.strokePath()
        }

        return ctx.makeImage()
    }

    func recognize(_ payload: ScribblePayload, completion: @escaping (ScribbleResult) -> Void) {
        queue.async {
            let t0 = ProcessInfo.processInfo.systemUptime
            let script = payload.parsedScript

            guard let cgImg = Self.renderStrokesToCGImage(payload) else {
                completion(ScribbleResult(text: "", raw: "", elapsedMs: 0, engine: "none"))
                return
            }

            // Optional local Ollama VLM override (set PENPAD_VLM_MODEL env or UserDefaults PenPadVLMModel)
            if let vlmModel = Self.configuredVLMModel(),
               let vlmText = Self.recognizeWithOllamaVLM(cgImage: cgImg, model: vlmModel, script: script) {
                let normalized = PersianTextNormalizer.normalize(vlmText, script: script)
                let ms = Int(((ProcessInfo.processInfo.systemUptime - t0) * 1000.0).rounded())
                completion(ScribbleResult(text: normalized, raw: vlmText, elapsedMs: ms, engine: "ollama:\(vlmModel)"))
                return
            }

            let raw = Self.recognizeWithAppleVision(cgImage: cgImg, script: script)
            let normalized = PersianTextNormalizer.normalize(raw, script: script)
            let ms = Int(((ProcessInfo.processInfo.systemUptime - t0) * 1000.0).rounded())
            completion(ScribbleResult(text: normalized, raw: raw, elapsedMs: ms, engine: "apple-vision"))
        }
    }

    private static func recognizeWithAppleVision(cgImage: CGImage, script: ScribbleScript) -> String {
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.minimumTextHeight = 0.04

        switch script {
        case .fa:
            req.recognitionLanguages = ["ar-SA", "ars-SA"]
            req.usesLanguageCorrection = false
        case .en:
            req.recognitionLanguages = ["en-US"]
            req.usesLanguageCorrection = true
        case .auto:
            req.recognitionLanguages = ["ar-SA", "en-US"]
            req.usesLanguageCorrection = false
        }

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([req])
        } catch {
            return ""
        }

        guard let obs = req.results, !obs.isEmpty else { return "" }

        // Sort lines top-to-bottom (Vision boundingBox origin is bottom-left)
        // For observations on roughly the same horizontal band, order RTL for Persian or LTR for English.
        let sorted = obs.sorted { a, b in
            let dy = a.boundingBox.midY - b.boundingBox.midY
            if abs(dy) > 0.14 {
                return dy > 0 // higher Y first = top line first
            }
            if script == .fa {
                return a.boundingBox.midX > b.boundingBox.midX
            }
            return a.boundingBox.midX < b.boundingBox.midX
        }

        return sorted
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: " ")
    }

    private static func configuredVLMModel() -> String? {
        if let env = ProcessInfo.processInfo.environment["PENPAD_VLM_MODEL"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !env.isEmpty {
            return env
        }
        if let saved = UserDefaults.standard.string(forKey: "PenPadVLMModel")?.trimmingCharacters(in: .whitespacesAndNewlines),
           !saved.isEmpty {
            return saved
        }
        return nil
    }

    private static func encodePNGData(from cgImage: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, "public.png" as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    private static func recognizeWithOllamaVLM(cgImage: CGImage, model: String, script: ScribbleScript) -> String? {
        guard let pngData = encodePNGData(from: cgImage),
              let url = URL(string: "http://127.0.0.1:11434/api/generate") else {
            return nil
        }

        let prompt: String
        switch script {
        case .fa:
            prompt = "Transcribe the handwritten Persian (Farsi) text in this image accurately. Output ONLY the exact transcribed text, nothing else."
        case .en:
            prompt = "Transcribe the handwritten English text in this image accurately. Output ONLY the exact transcribed text, nothing else."
        case .auto:
            prompt = "Transcribe the handwritten Persian (Farsi) and/or English text in this image accurately. Output ONLY the exact transcribed text, nothing else."
        }

        let payload: [String: Any] = [
            "model": model,
            "prompt": prompt,
            "images": [pngData.base64EncodedString()],
            "stream": false
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload, options: []) else { return nil }

        var request = URLRequest(url: url, timeoutInterval: 3.5)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        let sem = DispatchSemaphore(value: 0)
        var resultText: String? = nil

        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            defer { sem.signal() }
            guard error == nil,
                  let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let data = data,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let text = obj["response"] as? String else {
                return
            }
            let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty {
                resultText = cleaned
            }
        }
        task.resume()
        _ = sem.wait(timeout: .now() + 4.0)
        return resultText
    }
}
