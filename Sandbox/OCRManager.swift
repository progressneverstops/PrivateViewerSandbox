//
//  OCRManager.swift
//  Private Viewer
//
//  OCR text extraction from images using Vision framework
//

import Vision
import UIKit

class OCRManager {
    static let shared = OCRManager()
    
    private init() {}
    
    /// Extract text from an image file URL
    func extractText(from imageURL: URL, completion: @escaping (Result<String, Error>) -> Void) {
        guard let image = UIImage(contentsOfFile: imageURL.path),
              let cgImage = image.cgImage else {
            completion(.failure(NSError(domain: "OCRManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Could not load image"])))
            return
        }
        
        let request = VNRecognizeTextRequest { request, error in
            if let error = error {
                completion(.failure(error))
                return
            }
            
            var extractedText: [String] = []
            guard let observations = request.results as? [VNRecognizedTextObservation] else {
                completion(.success(""))
                return
            }
            
            for observation in observations {
                guard let topCandidate = observation.topCandidates(1).first else { continue }
                extractedText.append(topCandidate.string)
            }
            
            completion(.success(extractedText.joined(separator: "\n")))
        }
        
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try handler.perform([request])
            } catch {
                completion(.failure(error))
            }
        }
    }
    
    /// Extract text from image data
    func extractText(from imageData: Data, completion: @escaping (Result<String, Error>) -> Void) {
        guard let image = UIImage(data: imageData),
              let cgImage = image.cgImage else {
            completion(.failure(NSError(domain: "OCRManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Could not load image"])))
            return
        }
        
        let request = VNRecognizeTextRequest { request, error in
            if let error = error {
                completion(.failure(error))
                return
            }
            
            var extractedText: [String] = []
            guard let observations = request.results as? [VNRecognizedTextObservation] else {
                completion(.success(""))
                return
            }
            
            for observation in observations {
                guard let topCandidate = observation.topCandidates(1).first else { continue }
                extractedText.append(topCandidate.string)
            }
            
            completion(.success(extractedText.joined(separator: "\n")))
        }
        
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try handler.perform([request])
            } catch {
                completion(.failure(error))
            }
        }
    }
}

