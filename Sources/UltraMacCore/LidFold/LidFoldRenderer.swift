import CoreVideo
import Metal
import QuartzCore

/// Bends the live desktop away from the hinge, then softens the curved surface and its shadow.
@MainActor
final class LidFoldRenderer {
    private struct CaptureSurface: @unchecked Sendable {
        let buffer: CVPixelBuffer
        let texture: CVMetalTexture
    }

    enum RenderError: LocalizedError {
        case unavailable

        var errorDescription: String? { "Metal rendering is unavailable for Lid Fold." }
    }

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let surfacePipeline: MTLRenderPipelineState
    private let opticsPipeline: MTLRenderPipelineState
    private let textureCache: CVMetalTextureCache
    private let inFlight = DispatchSemaphore(value: 2)
    private var desktopTexture: MTLTexture?
    private var surfaceTexture: MTLTexture?

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw RenderError.unavailable
        }
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        let surface = MTLRenderPipelineDescriptor()
        surface.vertexFunction = library.makeFunction(name: "surfaceVertex")
        surface.fragmentFunction = library.makeFunction(name: "surfaceFragment")
        surface.colorAttachments[0].pixelFormat = .bgra8Unorm
        let optics = MTLRenderPipelineDescriptor()
        optics.vertexFunction = library.makeFunction(name: "opticsVertex")
        optics.fragmentFunction = library.makeFunction(name: "opticsFragment")
        optics.colorAttachments[0].pixelFormat = .bgra8Unorm
        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
        guard let cache else { throw RenderError.unavailable }

        self.device = device
        self.queue = queue
        surfacePipeline = try device.makeRenderPipelineState(descriptor: surface)
        opticsPipeline = try device.makeRenderPipelineState(descriptor: optics)
        textureCache = cache
    }

    func draw(on layer: CAMetalLayer, frame: CVPixelBuffer?, progress: Double, hingeTravel: Double) -> Bool {
        guard inFlight.wait(timeout: .now()) == .success else { return false }
        var submitted = false
        defer { if !submitted { inFlight.signal() } }

        guard let command = queue.makeCommandBuffer() else { return false }
        var captureSurface: CaptureSurface?
        if let frame {
            let width = CVPixelBufferGetWidth(frame)
            let height = CVPixelBufferGetHeight(frame)
            var pixelTexture: CVMetalTexture?
            CVMetalTextureCacheCreateTextureFromImage(nil, textureCache, frame, nil, .bgra8Unorm,
                                                       width, height, 0, &pixelTexture)
            guard let pixelTexture, let source = CVMetalTextureGetTexture(pixelTexture) else { return false }
            captureSurface = CaptureSurface(buffer: frame, texture: pixelTexture)
            if desktopTexture?.width != width || desktopTexture?.height != height || surfaceTexture == nil {
                let sourceDescriptor = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false
                )
                sourceDescriptor.storageMode = .private
                sourceDescriptor.usage = .shaderRead
                let surfaceDescriptor = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: true
                )
                surfaceDescriptor.storageMode = .private
                surfaceDescriptor.usage = [.renderTarget, .shaderRead]
                desktopTexture = device.makeTexture(descriptor: sourceDescriptor)
                surfaceTexture = device.makeTexture(descriptor: surfaceDescriptor)
            }
            guard let desktopTexture, let blit = command.makeBlitCommandEncoder() else { return false }
            blit.copy(from: source, sourceSlice: 0, sourceLevel: 0,
                      sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: width, height: height, depth: 1),
                      to: desktopTexture, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
            blit.endEncoding()
        }

        guard let desktopTexture, let surfaceTexture, let drawable = layer.nextDrawable() else { return false }
        let bend = Float(min(pow(progress * hingeTravel / 88, 1.16), 1))
        var fold = SIMD4(1.24 * bend, 0.22 * bend, Float(progress), 0)

        let surfacePass = MTLRenderPassDescriptor()
        surfacePass.colorAttachments[0].texture = surfaceTexture
        surfacePass.colorAttachments[0].loadAction = .clear
        surfacePass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1)
        surfacePass.colorAttachments[0].storeAction = .store
        guard let surface = command.makeRenderCommandEncoder(descriptor: surfacePass) else { return false }
        surface.setRenderPipelineState(surfacePipeline)
        surface.setVertexBytes(&fold, length: MemoryLayout<SIMD4<Float>>.size, index: 0)
        surface.setFragmentBytes(&fold, length: MemoryLayout<SIMD4<Float>>.size, index: 0)
        surface.setFragmentTexture(desktopTexture, index: 0)
        surface.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 130)
        surface.endEncoding()

        // Blur the projected surface together with its shadow, so the edge softens into black.
        guard let mipmaps = command.makeBlitCommandEncoder() else { return false }
        mipmaps.generateMipmaps(for: surfaceTexture)
        mipmaps.endEncoding()

        let opticsPass = MTLRenderPassDescriptor()
        opticsPass.colorAttachments[0].texture = drawable.texture
        opticsPass.colorAttachments[0].loadAction = .dontCare
        opticsPass.colorAttachments[0].storeAction = .store
        guard let optics = command.makeRenderCommandEncoder(descriptor: opticsPass) else { return false }
        optics.setRenderPipelineState(opticsPipeline)
        optics.setVertexBytes(&fold, length: MemoryLayout<SIMD4<Float>>.size, index: 0)
        optics.setFragmentTexture(surfaceTexture, index: 0)
        optics.setFragmentBytes(&fold, length: MemoryLayout<SIMD4<Float>>.size, index: 0)
        optics.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        optics.endEncoding()
        command.present(drawable)
        command.addCompletedHandler { [inFlight, captureSurface] _ in
            // Keep the IOSurface texture alive until the GPU has finished copying it.
            withExtendedLifetime(captureSurface) {}
            inFlight.signal()
        }
        submitted = true
        command.commit()
        return true
    }

    private static let shader = """
        #include <metal_stdlib>
        using namespace metal;

        struct FoldVertex {
            float4 position [[position]];
            float2 uv;
        };

        // Integrate a circular arc up from the hinge, then rotate that arc back into depth.
        // The first few rows stay flat so the Dock and the base of the screen feel attached.
        float2 projectSurface(float height, float4 fold) {
            constexpr float hingeBand = 0.055;
            float travel = max(0.0, height - hingeBand);
            float hinge = min(height, hingeBand);
            float curvature = fold.x / (1.0 - hingeBand);
            float phase = curvature * travel;
            float rise = curvature > 0.001 ? sin(phase) / curvature : travel;
            float depth = curvature > 0.001 ? (1.0 - cos(phase)) / curvature : 0.0;
            float tilt = fold.y * smoothstep(0.0, 0.14, travel);
            float rotatedRise = rise * cos(tilt) - depth * sin(tilt);
            float rotatedDepth = rise * sin(tilt) + depth * cos(tilt);
            float perspective = 1.0 / (1.0 + rotatedDepth / 1.65);
            float projectedHeight = hinge + rotatedRise * perspective;
            return float2(projectedHeight, perspective);
        }

        vertex FoldVertex surfaceVertex(uint index [[vertex_id]], constant float4& fold [[buffer(0)]]) {
            float height = float(index / 2) / 64.0;
            float side = float(index & 1);
            float2 projection = projectSurface(height, fold);
            return {float4((side * 2.0 - 1.0) * projection.y, projection.x * 2.0 - 1.0, 0.0, 1.0),
                    float2(side, 1.0 - height)};
        }

        fragment float4 surfaceFragment(FoldVertex in [[stage_in]],
                                        texture2d<float> desktop [[texture(0)]],
                                        constant float4& fold [[buffer(0)]]) {
            constexpr sampler linear(coord::normalized, address::clamp_to_edge, filter::linear);
            float amount = fold.z;
            float height = 1.0 - in.uv.y;
            float edgeShade = 0.40 * smoothstep(0.12, 0.84, amount) * height * height;
            float shadowFront = mix(-0.16, 1.18, smoothstep(0.51, 0.93, amount));
            float crease = 1.0 - smoothstep(shadowFront - 0.23, shadowFront + 0.10, height);
            float ambientLight = (1.0 - edgeShade) * (1.0 - 0.96 * crease);
            float3 color = desktop.sample(linear, in.uv).rgb * ambientLight;
            return float4(color, 1.0);
        }

        struct OpticsVertex {
            float4 position [[position]];
            float2 uv;
            float freeEdge [[flat]];
        };

        vertex OpticsVertex opticsVertex(uint index [[vertex_id]], constant float4& fold [[buffer(0)]]) {
            float2 uv = float2(float((index << 1) & 2), float(index & 2));
            return {float4(uv * float2(2.0, -2.0) + float2(-1.0, 1.0), 0.0, 1.0),
                    uv, projectSurface(1.0, fold).x};
        }

        fragment float4 opticsFragment(OpticsVertex in [[stage_in]],
                                       texture2d<float> surface [[texture(0)]],
                                       constant float4& fold [[buffer(0)]]) {
            constexpr sampler linear(coord::normalized, address::clamp_to_edge,
                                     filter::linear, mip_filter::linear);
            float depth = saturate((1.0 - in.uv.y) / in.freeEdge);
            float radius = 48.0 * smoothstep(0.04, 0.57, fold.z) * depth * depth * depth;
            radius *= float(surface.get_width()) / 2000.0;
            float lod = log2(max(1.0, radius * 0.52));
            float2 offset = radius * 0.29 / float2(surface.get_width(), surface.get_height());
            float3 color = surface.sample(linear, in.uv + offset, level(lod)).rgb;
            color += surface.sample(linear, in.uv - offset, level(lod)).rgb;
            color += surface.sample(linear, in.uv + float2(-offset.x, offset.y), level(lod)).rgb;
            color += surface.sample(linear, in.uv + float2(offset.x, -offset.y), level(lod)).rgb;

            float lastLight = 1.0 - smoothstep(0.75, 0.94, fold.z);
            return float4(color * (0.25 * lastLight), 1.0);
        }
        """
}
