//
//  AIPerformanceMetrics.swift
//  Private Viewer
//
//  Tracks limited performance metrics for AI interactions
//

import Foundation

struct ModelMetrics: Codable {
    let model: String
    var totalRequests: Int
    var successfulRequests: Int
    var failedRequests: Int
    var averageResponseTime: TimeInterval
    var totalTokens: Int
    var averageTokens: Int
    var qualityScores: [String: Int] // quality -> count
    
    init(model: String) {
        self.model = model
        self.totalRequests = 0
        self.successfulRequests = 0
        self.failedRequests = 0
        self.averageResponseTime = 0
        self.totalTokens = 0
        self.averageTokens = 0
        self.qualityScores = [:]
    }
}

final class AIPerformanceMetrics: ObservableObject {
    static let shared = AIPerformanceMetrics()
    
    @Published var modelMetrics: [String: ModelMetrics] = [:]
    @Published var totalInteractions: Int = 0
    @Published var overallSuccessRate: Double = 0.0
    @Published var overallAverageResponseTime: TimeInterval = 0.0
    
    private let metricsFileURL: URL
    
    private init() {
        let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.metricsFileURL = documentsPath.appendingPathComponent("PrivateViewer/AI_Interactions/metrics.json")
        
        loadMetrics()
    }
    
    func recordInteraction(
        model: AIModel,
        success: Bool,
        responseTime: TimeInterval,
        tokensUsed: Int,
        qualityScore: AIInteraction.QualityScore? = nil
    ) {
        let modelName = model.rawValue
        
        if modelMetrics[modelName] == nil {
            modelMetrics[modelName] = ModelMetrics(model: modelName)
        }
        
        guard var metrics = modelMetrics[modelName] else { return }
        
        metrics.totalRequests += 1
        if success {
            metrics.successfulRequests += 1
        } else {
            metrics.failedRequests += 1
        }
        
        // Update average response time
        let totalTime = metrics.averageResponseTime * Double(metrics.totalRequests - 1) + responseTime
        metrics.averageResponseTime = totalTime / Double(metrics.totalRequests)
        
        // Update token metrics
        metrics.totalTokens += tokensUsed
        metrics.averageTokens = metrics.totalTokens / metrics.totalRequests
        
        // Update quality scores
        if let quality = qualityScore {
            metrics.qualityScores[quality.rawValue, default: 0] += 1
        }
        
        modelMetrics[modelName] = metrics
        
        // Update overall metrics
        updateOverallMetrics()
        
        // Save to disk
        saveMetrics()
    }
    
    private func updateOverallMetrics() {
        totalInteractions = modelMetrics.values.reduce(0) { $0 + $1.totalRequests }
        
        let totalSuccessful = modelMetrics.values.reduce(0) { $0 + $1.successfulRequests }
        overallSuccessRate = totalInteractions > 0 ? Double(totalSuccessful) / Double(totalInteractions) : 0.0
        
        let totalTime = modelMetrics.values.reduce(0.0) { $0 + ($1.averageResponseTime * Double($1.totalRequests)) }
        overallAverageResponseTime = totalInteractions > 0 ? totalTime / Double(totalInteractions) : 0.0
    }
    
    private func saveMetrics() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        
        if let data = try? encoder.encode(modelMetrics) {
            try? data.write(to: metricsFileURL)
        }
    }
    
    private func loadMetrics() {
        guard let data = try? Data(contentsOf: metricsFileURL),
              let loaded = try? JSONDecoder().decode([String: ModelMetrics].self, from: data) else {
            return
        }
        
        modelMetrics = loaded
        updateOverallMetrics()
    }
    
    func getMetricsForModel(_ model: AIModel) -> ModelMetrics? {
        return modelMetrics[model.rawValue]
    }
    
    func resetMetrics() {
        modelMetrics.removeAll()
        totalInteractions = 0
        overallSuccessRate = 0.0
        overallAverageResponseTime = 0.0
        saveMetrics()
    }
}
