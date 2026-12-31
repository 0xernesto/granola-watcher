/// Reads process identities and stream activity from Core Audio without capturing audio.
import CoreAudio
import Foundation

struct AudioProcess: Equatable, Sendable {
    let bundleID: String
    let isRunningInput: Bool
    let isRunningOutput: Bool
}

struct AudioProcessReader {
    private enum ReadError: Error {
        case listSize(OSStatus)
        case processList(OSStatus)
        case property(AudioObjectID, AudioObjectPropertySelector, OSStatus)
    }

    func read() throws -> [AudioProcess] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var list = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        let sizeStatus = AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size)
        guard sizeStatus == noErr else { throw ReadError.listSize(sizeStatus) }
        guard size > 0 else { return [] }

        let stride = MemoryLayout<AudioObjectID>.stride
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / stride)
        let status = AudioObjectGetPropertyData(system, &list, 0, nil, &size, &ids)
        guard status == noErr else { throw ReadError.processList(status) }

        // The list can shrink between the size and data reads.
        return try ids.prefix(Int(size) / stride).compactMap(readProcess)
    }

    private func readProcess(_ id: AudioObjectID) throws -> AudioProcess? {
        do {
            var bundle: Unmanaged<CFString>?
            try readProperty(kAudioProcessPropertyBundleID, of: id, into: &bundle)
            guard let bundleID = bundle?.takeRetainedValue() else { return nil }

            var input: UInt32 = 0
            var output: UInt32 = 0
            try readProperty(kAudioProcessPropertyIsRunningInput, of: id, into: &input)
            try readProperty(kAudioProcessPropertyIsRunningOutput, of: id, into: &output)
            return AudioProcess(
                bundleID: bundleID as String, isRunningInput: input != 0, isRunningOutput: output != 0
            )
        } catch ReadError.property(_, _, kAudioHardwareBadObjectError),
                ReadError.property(_, _, kAudioHardwareUnknownPropertyError) {
            // The process exited or does not expose the requested property.
            return nil
        }
    }

    private func readProperty<Value>(
        _ selector: AudioObjectPropertySelector, of id: AudioObjectID, into value: inout Value
    ) throws {
        var property = address(selector)
        var size = UInt32(MemoryLayout<Value>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(id, &property, 0, nil, &size, $0)
        }
        guard status == noErr else { throw ReadError.property(id, selector, status) }
    }

    private func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
    }
}
