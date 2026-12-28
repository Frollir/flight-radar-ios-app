#if canImport(FoundationNetworking)
import Foundation
import FoundationNetworking

/// Swift 5.8 on Linux has no async URLSession.
extension URLSession {
    func data(from url: URL) async throws -> (Data, URLResponse) {
        try await withCheckedThrowingContinuation { c in
            dataTask(with: url) { d, r, e in
                if let d = d, let r = r { c.resume(returning: (d, r)) } else { c.resume(throwing: e ?? URLError(.unknown)) }
            }.resume()
        }
    }
}
#endif
