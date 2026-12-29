import CoreImage.CIFilterBuiltins
import SwiftUI
import Vision
import VisionKit

/// Системный сканер документов iOS: сам находит края, выравнивает и даёт поправить углы.
struct DocumentCamera: UIViewControllerRepresentable {
    var done: ([UIImage]) -> Void
    static var available: Bool { VNDocumentCameraViewController.isSupported }

    func makeCoordinator() -> Coordinator { Coordinator(done) }
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController { let c = VNDocumentCameraViewController(); c.delegate = context.coordinator; return c }
    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let done: ([UIImage]) -> Void
        init(_ done: @escaping ([UIImage]) -> Void) { self.done = done }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) { done((0..<min(scan.pageCount, 2)).map { scan.imageOfPage(at: $0) }) }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { done([]) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { done([]) }
    }
}

/// Обработка снимков и чтение текста. Всё считает сам телефон.
enum Reader {
    /// Ровно стоящий снимок разумного размера, без геометок и прочих метаданных
    static func tidy(_ image: UIImage, side: CGFloat = 2000) -> UIImage {
        let w = image.size.width * image.scale, h = image.size.height * image.scale, k = min(1, side / max(w, h, 1)), size = CGSize(width: max(1, (w * k).rounded()), height: max(1, (h * k).rounded()))
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }
    static func turned(_ image: UIImage) -> UIImage {
        guard let cg = image.cgImage else { return image }
        return tidy(UIImage(cgImage: cg, scale: 1, orientation: .right))
    }
    /// Готовое фото из галереи: находим документ и выпрямляем. Не нашли, берём снимок целиком.
    static func flattened(_ source: UIImage) async -> UIImage {
        let image = tidy(source, side: 3000)
        return await Task.detached(priority: .userInitiated) {
            guard let cg = image.cgImage else { return image }
            let request = VNDetectDocumentSegmentationRequest()
            try? VNImageRequestHandler(cgImage: cg).perform([request])
            guard let r = request.results?.first, r.confidence > 0.6, r.boundingBox.width * r.boundingBox.height > 0.08 else { return tidy(image) }
            let ci = CIImage(cgImage: cg), size = ci.extent.size, filter = CIFilter.perspectiveCorrection()
            func point(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * size.width, y: p.y * size.height) }
            filter.inputImage = ci; filter.topLeft = point(r.topLeft); filter.topRight = point(r.topRight); filter.bottomLeft = point(r.bottomLeft); filter.bottomRight = point(r.bottomRight)
            guard let out = filter.outputImage, let flat = CIContext().createCGImage(out, from: out.extent) else { return tidy(image) }
            return tidy(UIImage(cgImage: flat))
        }.value
    }
    static func lines(_ image: UIImage, languages: [String]) async -> [String] {
        await Task.detached(priority: .userInitiated) {
            guard let cg = image.cgImage else { return [] }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate; request.usesLanguageCorrection = false
            let known = Set((try? request.supportedRecognitionLanguages()) ?? [])
            request.recognitionLanguages = languages.filter(known.contains)
            try? VNImageRequestHandler(cgImage: cg).perform([request])
            return (request.results ?? []).sorted { abs($0.boundingBox.midY - $1.boundingBox.midY) > 0.02 ? $0.boundingBox.midY > $1.boundingBox.midY : $0.boundingBox.minX < $1.boundingBox.minX }.compactMap { $0.topCandidates(1).first?.string }
        }.value
    }
    /// Русский текст для чтения и машинная зона (она всегда латиницей)
    static func read(_ image: UIImage) async -> (text: [String], mrz: MRZ?) {
        async let latin = lines(image, languages: ["en-US"])
        async let both = lines(image, languages: ["ru-RU", "en-US"])
        let mrz = MRZ.parse(await latin), text = await both.filter { !($0.filter { $0 == "<" || $0 == "«" }.count > 2) }
        return (text, mrz)
    }
}
