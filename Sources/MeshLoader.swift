import Foundation
import Metal
import simd

struct VertexOD3D {
    var position: SIMD3<Float>
    var normal: SIMD3<Float>
    var uv: SIMD2<Float>
    var ao: Float
}

struct SubMesh {
    let name: String
    let materialID: UInt32
    let wheelIndex: Int32      // -1 body, 0 FL, 1 FR, 2 RL, 3 RR
    let pivot: SIMD3<Float>
    let vertexBuffer: MTLBuffer
    let indexBuffer: MTLBuffer
    let indexCount: Int
    let isGlass: Bool
    let isFrontWheel: Bool
}

final class CarModel {
    let meshes: [SubMesh]
    let exhaustAnchor: SIMD3<Float>
    let wheelPivots: [SIMD3<Float>] // FL, FR, RL, RR
    let totalTriangles: Int

    init?(url: URL, device: MTLDevice) {
        guard let data = try? Data(contentsOf: url), data.count >= 12 + 12 + 48 else {
            return nil
        }
        var offset = 0
        func readBytes(_ count: Int) -> Data? {
            guard offset + count <= data.count else { return nil }
            let s = data.subdata(in: offset..<(offset + count))
            offset += count
            return s
        }
        func read<T>(_ type: T.Type) -> T? {
            let size = MemoryLayout<T>.stride
            guard let sub = readBytes(size) else { return nil }
            return sub.withUnsafeBytes { $0.load(as: T.self) }
        }
        func readVec3() -> SIMD3<Float>? {
            guard let x = read(Float.self), let y = read(Float.self), let z = read(Float.self) else { return nil }
            return SIMD3<Float>(x, y, z)
        }

        guard let magicData = readBytes(4), String(data: magicData, encoding: .ascii) == "OD3D",
              let version = read(UInt32.self), version == 1,
              let meshCount = read(UInt32.self),
              let ex = readVec3() else {
            return nil
        }
        self.exhaustAnchor = ex

        var pivots: [SIMD3<Float>] = []
        for _ in 0..<4 {
            guard let p = readVec3() else { return nil }
            pivots.append(p)
        }
        self.wheelPivots = pivots

        var loaded: [SubMesh] = []
        var triSum = 0
        for _ in 0..<meshCount {
            guard let nameLen = read(UInt32.self),
                  let nameData = readBytes(Int(nameLen)),
                  let name = String(data: nameData, encoding: .utf8),
                  let matID = read(UInt32.self),
                  let wheelIdx = read(Int32.self),
                  let vertCount = read(UInt32.self),
                  let idxCount = read(UInt32.self),
                  let pivot = readVec3() else {
                return nil
            }
            let vertBytesLen = Int(vertCount) * 36 // 9 floats packed
            let idxBytesLen = Int(idxCount) * 4
            guard let vertRaw = readBytes(vertBytesLen),
                  let idxRaw = readBytes(idxBytesLen) else {
                return nil
            }

            // Convert tightly packed 9-float records into SIMD-aligned VertexOD3D (or float array buffer)
            guard let vBuf = vertRaw.withUnsafeBytes({ ptr -> MTLBuffer? in
                device.makeBuffer(bytes: ptr.baseAddress!, length: vertBytesLen, options: .storageModeShared)
            }),
            let iBuf = idxRaw.withUnsafeBytes({ ptr -> MTLBuffer? in
                device.makeBuffer(bytes: ptr.baseAddress!, length: idxBytesLen, options: .storageModeShared)
            }) else {
                return nil
            }

            loaded.append(SubMesh(
                name: name,
                materialID: matID,
                wheelIndex: wheelIdx,
                pivot: pivot,
                vertexBuffer: vBuf,
                indexBuffer: iBuf,
                indexCount: Int(idxCount),
                isGlass: (matID == 3),
                isFrontWheel: (wheelIdx == 0 || wheelIdx == 1)
            ))
            triSum += Int(idxCount) / 3
        }
        self.meshes = loaded
        self.totalTriangles = triSum
    }
}
