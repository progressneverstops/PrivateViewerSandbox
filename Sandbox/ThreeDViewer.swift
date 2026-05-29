//
//  ThreeDViewer.swift
//  Private Viewer
//
//  Native 3D viewing:
//  - Prefer Quick Look for USDZ (best UX)
//  - SceneKit native loading for GLB/GLTF (iOS 12+)
//  - ModelIO pipeline for OBJ/DAE/USD*/SCN formats
//  - Three.js WebView fallback for files SceneKit can't load
//  - Auto-fit camera with extended zoom range
//

import SwiftUI
import SceneKit
import WebKit

struct ThreeDViewer: View {
    let file: HTMLFile
    private let renderer: Model3DRendering = ThreeDRenderingContract.renderer

    private var ext: String {
        (file.fileName as NSString).pathExtension.lowercased()
    }

    /// Whether this format can use the Three.js WebView fallback
    private var canUseWebFallback: Bool {
        ["glb", "gltf", "obj", "fbx"].contains(ext)
    }

    var body: some View {
        Group {
            if renderer.renderMode(for: file.fileURL) == .quickLook {
                QuickLookPreview(url: file.fileURL)
            } else if let scene = renderer.loadScene(url: file.fileURL) {
                SceneKitView(scene: scene)
                    .background(Color.black)
                    .overlay(alignment: .topLeading) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("3D View (Native)")
                                .font(.caption)
                            Text("Pinch to zoom • Drag to rotate")
                                .font(.caption2)
                                .foregroundColor(.gray)
                        }
                        .padding(8)
                        .background(Color.black.opacity(0.6))
                        .foregroundColor(.white)
                        .cornerRadius(8)
                        .padding()
                    }
            } else if canUseWebFallback {
                // Three.js WebView fallback for GLB/GLTF/OBJ that SceneKit couldn't load
                ThreeJSWebViewer(fileURL: file.fileURL, ext: ext)
                    .background(Color.black)
                    .overlay(alignment: .topLeading) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("3D View (Three.js)")
                                .font(.caption)
                            Text("Pinch to zoom • Drag to rotate")
                                .font(.caption2)
                                .foregroundColor(.gray)
                        }
                        .padding(8)
                        .background(Color.black.opacity(0.6))
                        .foregroundColor(.white)
                        .cornerRadius(8)
                        .padding()
                    }
            } else {
                Fallback3DView(ext: ext)
            }
        }
        .navigationTitle(file.fileName)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Custom SceneKit UIViewRepresentable with Better Zoom

struct SceneKitView: UIViewRepresentable {
    let scene: SCNScene
    
    func makeUIView(context: Context) -> SCNView {
        let scnView = SCNView()
        scnView.scene = scene
        scnView.backgroundColor = .black
        
        // Enable camera control
        scnView.allowsCameraControl = true
        
        // Enable default lighting
        scnView.autoenablesDefaultLighting = true
        
        // Performance options
        scnView.antialiasingMode = .multisampling4X
        
        // Calculate bounding box and set up camera
        setupCamera(for: scnView)
        
        return scnView
    }
    
    func updateUIView(_ scnView: SCNView, context: Context) {
        // No updates needed
    }
    
    private func setupCamera(for scnView: SCNView) {
        guard let scene = scnView.scene else { return }
        
        // Calculate bounding box of entire scene
        let (minBounds, maxBounds) = scene.rootNode.boundingBox
        
        let size = SCNVector3(
            maxBounds.x - minBounds.x,
            maxBounds.y - minBounds.y,
            maxBounds.z - minBounds.z
        )
        
        let center = SCNVector3(
            (minBounds.x + maxBounds.x) / 2,
            (minBounds.y + maxBounds.y) / 2,
            (minBounds.z + maxBounds.z) / 2
        )
        
        // Calculate the maximum dimension
        let maxDimension = max(size.x, max(size.y, size.z))
        
        // Handle edge case of empty/tiny models
        let safeDimension = maxDimension > 0.001 ? maxDimension : 1.0
        
        // Create camera node
        let cameraNode = SCNNode()
        let camera = SCNCamera()
        
        // Set up camera for good viewing distance
        // Position camera at 2.5x the max dimension for good default view
        let distance = safeDimension * 2.5
        
        // Configure camera properties for extended zoom range
        camera.fieldOfView = 50  // Slightly narrower FOV for less distortion
        camera.zNear = Double(safeDimension * 0.001)  // Very close clipping plane (0.1% of size)
        camera.zFar = Double(safeDimension * 100)     // Far clipping plane (100x size)
        
        // Enable HDR for better lighting
        camera.wantsHDR = true
        
        // Set minimum/maximum field of view for zoom limits
        // Smaller FOV = more zoom in, larger FOV = more zoom out
        camera.fieldOfView = 50
        
        cameraNode.camera = camera
        cameraNode.name = "AutoFitCamera"
        
        // Position camera looking at center, from a reasonable distance
        // Slightly elevated and offset for typical 3D viewing
        cameraNode.position = SCNVector3(
            center.x + Float(distance) * 0.3,   // Slight X offset
            center.y + Float(distance) * 0.4,   // Elevated Y position
            center.z + Float(distance)          // Z distance
        )
        
        // Look at the center of the model
        cameraNode.look(at: center)
        
        // Remove any existing camera
        scene.rootNode.childNodes.filter { $0.camera != nil }.forEach { $0.removeFromParentNode() }
        
        // Add our camera
        scene.rootNode.addChildNode(cameraNode)
        
        // Set as point of view
        scnView.pointOfView = cameraNode
        
        // Configure default camera controller for better zoom behavior
        let cameraController = scnView.defaultCameraController
        
        // Allow deeper zoom in (closer to object)
        cameraController.minimumVerticalAngle = -89
        cameraController.maximumVerticalAngle = 89
        
        // Increase interaction speeds for better responsiveness
        cameraController.interactionMode = .orbitTurntable
        
        // Set target to center of model
        cameraController.target = center
        
        print("📐 3D Camera Setup:")
        print("   Model size: \(size.x) x \(size.y) x \(size.z)")
        print("   Model center: \(center)")
        print("   Camera distance: \(distance)")
        print("   zNear: \(camera.zNear), zFar: \(camera.zFar)")
    }
}

// MARK: - Three.js WebView Fallback

/// Renders GLB/GLTF/OBJ files using Three.js in a WKWebView when SceneKit can't load them.
struct ThreeJSWebViewer: UIViewRepresentable {
    let fileURL: URL
    let ext: String

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        // Allow file access for loading the local model
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = false

        let html = threeJSHTML(for: fileURL)
        // Load from the file's directory so relative paths resolve
        let baseURL = fileURL.deletingLastPathComponent()
        webView.loadHTMLString(html, baseURL: baseURL)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    static func dismantleUIView(_ webView: WKWebView, coordinator: ()) {
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.loadHTMLString("", baseURL: nil)
    }

    private func threeJSHTML(for url: URL) -> String {
        let fileName = url.lastPathComponent
        // Determine which loader to use based on extension
        let loaderImport: String
        let loaderClass: String
        switch ext {
        case "glb", "gltf":
            loaderImport = "import { GLTFLoader } from 'https://cdn.jsdelivr.net/npm/three@0.160.0/examples/jsm/loaders/GLTFLoader.js';"
            loaderClass = "GLTFLoader"
        case "obj":
            loaderImport = "import { OBJLoader } from 'https://cdn.jsdelivr.net/npm/three@0.160.0/examples/jsm/loaders/OBJLoader.js';"
            loaderClass = "OBJLoader"
        case "fbx":
            loaderImport = "import { FBXLoader } from 'https://cdn.jsdelivr.net/npm/three@0.160.0/examples/jsm/loaders/FBXLoader.js';"
            loaderClass = "FBXLoader"
        default:
            loaderImport = "import { GLTFLoader } from 'https://cdn.jsdelivr.net/npm/three@0.160.0/examples/jsm/loaders/GLTFLoader.js';"
            loaderClass = "GLTFLoader"
        }

        return """
        <!DOCTYPE html>
        <html><head>
        <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
        <style>
            * { margin: 0; padding: 0; }
            html, body { width: 100%; height: 100%; overflow: hidden; background: #000; }
            canvas { display: block; width: 100%; height: 100%; touch-action: none; }
            #loading {
                position: absolute; top: 50%; left: 50%; transform: translate(-50%, -50%);
                color: #888; font-family: -apple-system, sans-serif; font-size: 14px;
                text-align: center;
            }
            .spinner { width: 32px; height: 32px; border: 3px solid #333; border-top: 3px solid #007AFF;
                border-radius: 50%; animation: spin 1s linear infinite; margin: 0 auto 12px; }
            @keyframes spin { to { transform: rotate(360deg); } }
        </style>
        </head><body>
        <div id="loading"><div class="spinner"></div>Loading 3D model…</div>
        <script type="importmap">
        { "imports": { "three": "https://cdn.jsdelivr.net/npm/three@0.160.0/build/three.module.js" } }
        </script>
        <script type="module">
        import * as THREE from 'three';
        import { OrbitControls } from 'https://cdn.jsdelivr.net/npm/three@0.160.0/examples/jsm/controls/OrbitControls.js';
        \(loaderImport)

        const scene = new THREE.Scene();
        scene.background = new THREE.Color(0x111111);

        const camera = new THREE.PerspectiveCamera(50, window.innerWidth / window.innerHeight, 0.01, 10000);
        const renderer = new THREE.WebGLRenderer({ antialias: true });
        renderer.setSize(window.innerWidth, window.innerHeight);
        renderer.setPixelRatio(window.devicePixelRatio);
        renderer.outputColorSpace = THREE.SRGBColorSpace;
        renderer.toneMapping = THREE.ACESFilmicToneMapping;
        renderer.toneMappingExposure = 1.2;
        document.body.appendChild(renderer.domElement);

        // Lighting
        const ambientLight = new THREE.AmbientLight(0xffffff, 0.6);
        scene.add(ambientLight);
        const dirLight = new THREE.DirectionalLight(0xffffff, 1.2);
        dirLight.position.set(5, 10, 7);
        scene.add(dirLight);
        const fillLight = new THREE.DirectionalLight(0xffffff, 0.4);
        fillLight.position.set(-5, 2, -5);
        scene.add(fillLight);

        // Controls
        const controls = new OrbitControls(camera, renderer.domElement);
        controls.enableDamping = true;
        controls.dampingFactor = 0.1;

        // Load model
        const loader = new \(loaderClass)();
        loader.load(
            '\(fileName)',
            (result) => {
                document.getElementById('loading').remove();
                const model = result.scene || result;
                scene.add(model);

                // Auto-fit camera
                const box = new THREE.Box3().setFromObject(model);
                const size = box.getSize(new THREE.Vector3());
                const center = box.getCenter(new THREE.Vector3());
                const maxDim = Math.max(size.x, size.y, size.z);
                const dist = maxDim * 2.0;

                camera.position.set(center.x + dist * 0.3, center.y + dist * 0.4, center.z + dist);
                camera.lookAt(center);
                controls.target.copy(center);
                controls.update();
            },
            (progress) => {
                if (progress.total > 0) {
                    const pct = Math.round((progress.loaded / progress.total) * 100);
                    const el = document.getElementById('loading');
                    if (el) el.innerHTML = '<div class="spinner"></div>Loading… ' + pct + '%';
                }
            },
            (error) => {
                const el = document.getElementById('loading');
                if (el) el.innerHTML = 'Failed to load model';
                console.error('Load error:', error);
            }
        );

        // Resize
        window.addEventListener('resize', () => {
            camera.aspect = window.innerWidth / window.innerHeight;
            camera.updateProjectionMatrix();
            renderer.setSize(window.innerWidth, window.innerHeight);
        });

        // Animate
        function animate() {
            requestAnimationFrame(animate);
            controls.update();
            renderer.render(scene, camera);
        }
        animate();
        </script>
        </body></html>
        """
    }
}

// MARK: - Minimal Fallback View (for truly unsupported formats)

private struct Fallback3DView: View {
    let ext: String

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "cube.transparent")
                .font(.system(size: 56))
                .foregroundColor(.secondary)

            Text("Unsupported 3D format")
                .font(.headline)

            Text("Format: .\(ext)\n\nConvert to .usdz or .glb for viewing.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemBackground))
    }
}
