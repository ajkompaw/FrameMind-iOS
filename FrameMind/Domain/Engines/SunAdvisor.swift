import CoreGraphics
import Foundation

// MARK: - Solar math (pure, on-device, no network)

/// One optional solar/compass reading. When the user grants location access the app
/// computes the sun's position locally with NOAA's approximate equations; nothing is
/// sent anywhere. `headingDegrees` is where the camera points (0 = north, 90 = east).
struct SolarObservation: Sendable, Equatable {
    let latitude: Double
    let longitude: Double
    let headingDegrees: Double?
    let date: Date
    let utcOffsetHours: Double
}

struct SolarPosition: Sendable, Equatable {
    /// Degrees above the horizon (-90...90).
    let altitudeDegrees: Double
    /// Clockwise from true north (0 = N, 90 = E, 180 = S, 270 = W).
    let azimuthDegrees: Double

    var isDaylight: Bool { altitudeDegrees > -0.5 }
}

enum SolarMath {
    /// NOAA-style approximate solar position. Accurate to roughly 1-2 degrees, which is
    /// more than enough for lighting/pose guidance.
    static func position(for observation: SolarObservation) -> SolarPosition {
        let lat = observation.latitude * .pi / 180.0
        let lon = observation.longitude
        let offsetSeconds = Int((observation.utcOffsetHours * 3600.0).rounded())
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: offsetSeconds) ?? TimeZone(identifier: "UTC")!
        let components = calendar.dateComponents([.day, .hour, .minute, .second], from: observation.date)
        let dayOfYear = calendar.ordinality(of: .day, in: .year, for: observation.date) ?? 1
        let hour = Double(components.hour ?? 12)
            + Double(components.minute ?? 0) / 60.0
            + Double(components.second ?? 0) / 3600.0

        let gamma = 2.0 * .pi / 365.0 * (Double(dayOfYear) - 1.0 + (hour - 12.0) / 24.0)
        let equationOfTime = 229.18 * (0.000075
            + 0.001868 * cos(gamma)
            - 0.032077 * sin(gamma)
            - 0.014615 * cos(2 * gamma)
            - 0.040849 * sin(2 * gamma))
        let declination = 0.006918
            - 0.399912 * cos(gamma)
            + 0.070257 * sin(gamma)
            - 0.006758 * cos(2 * gamma)
            + 0.000907 * sin(2 * gamma)
            - 0.002697 * cos(3 * gamma)
            + 0.00148 * sin(3 * gamma)

        let timeOffset = equationOfTime + 4.0 * lon - 60.0 * observation.utcOffsetHours
        let trueSolarTimeMinutes = hour * 60.0 + timeOffset
        var hourAngleDegrees = trueSolarTimeMinutes / 4.0 - 180.0
        while hourAngleDegrees > 180 { hourAngleDegrees -= 360 }
        while hourAngleDegrees < -180 { hourAngleDegrees += 360 }
        let hourAngle = hourAngleDegrees * .pi / 180.0

        // Local ENU sun vector: east, north, up.
        let east = -cos(declination) * sin(hourAngle)
        let north = cos(lat) * sin(declination) - sin(lat) * cos(declination) * cos(hourAngle)
        let up = sin(lat) * sin(declination) + cos(lat) * cos(declination) * cos(hourAngle)

        let altitude = asin(max(-1.0, min(1.0, up))) * 180.0 / .pi
        var azimuth = atan2(east, north) * 180.0 / .pi
        if azimuth < 0 { azimuth += 360.0 }
        return SolarPosition(altitudeDegrees: altitude, azimuthDegrees: azimuth)
    }
}

// MARK: - Sun/shadow insight

enum SunPlacement: String, Sendable, Equatable {
    case front
    case sideLeft
    case sideRight
    case back
    case overhead
    case belowHorizon
    case indoor
    case unknown

    var displayName: String {
        switch self {
        case .front: return "Sun behind you"
        case .sideLeft: return "Side sun · camera left"
        case .sideRight: return "Side sun · camera right"
        case .back: return "Sun behind subject"
        case .overhead: return "High overhead sun"
        case .belowHorizon: return "Sun below horizon"
        case .indoor: return "Indoor light"
        case .unknown: return "Reading light…"
        }
    }
}

enum SunSource: String, Sendable, Equatable {
    case location
    case image

    var displayName: String {
        switch self {
        case .location: return "Location + compass + scene"
        case .image: return "Scene light analysis"
        }
    }
}

struct SunInsight: Sendable, Equatable {
    let placement: SunPlacement
    let source: SunSource
    let altitudeDegrees: Double?
    let azimuthDegrees: Double?
    /// Vision-normalized point where the key light can be drawn on the overlay.
    let overlayPoint: CGPoint
    /// Which side shadows fall toward (opposite the key light).
    let shadowSide: OpenSide
    let title: String
    let instruction: String
    let poseHint: String
    let reason: String
    let isHarsh: Bool
    let confidence: Double
}

/// Compares computed sun geometry with what the frame actually shows (bright side,
/// backlight, harshness, indoor/outdoor labels) and recommends where to place the
/// subject for flattering natural light.
enum SunAdvisor {
    static func insight(
        snapshot: SceneSnapshot,
        solar: SolarObservation?,
        pose: PosePreset?
    ) -> SunInsight {
        let composition = snapshot.composition
        let surroundings = snapshot.surroundings
        let lighting = snapshot.lighting
        let environment = surroundings.environment

        let isIndoor = environment == .indoor || environment == .cafe || environment == .stage
        if isIndoor {
            let lightSide = composition.brightestSide
            let shadowSide = opposite(lightSide)
            let sideWord = lightSide == .left ? "left" : (lightSide == .right ? "right" : "window/lamp")
            let instruction = lightSide == .center
                ? "You're indoors, so the sun doesn't light this shot. Find the brightest window or lamp, step 1-2 steps away and turn the subject 45° toward it."
                : "You're indoors. Turn the subject 45° toward the bright \(sideWord) side and keep the background one step darker for depth."
            let hint = poseHint(for: .indoor, pose: pose, environment: environment)
            return SunInsight(
                placement: .indoor,
                source: solar == nil ? .image : .location,
                altitudeDegrees: solar.map { SolarMath.position(for: $0).altitudeDegrees },
                azimuthDegrees: solar.map { SolarMath.position(for: $0).azimuthDegrees },
                overlayPoint: clampPoint(composition.brightestPoint),
                shadowSide: shadowSide,
                title: "Indoor light · \(sideWord)",
                instruction: instruction,
                poseHint: hint,
                reason: "Scan reads \(environment.displayName.lowercased()); sun position is ignored indoors and the brightest side of the frame becomes the key light.",
                isHarsh: lighting.condition == .harsh || lighting.condition == .overexposed,
                confidence: lighting.condition == .balanced ? 0.78 : 0.62
            )
        }

        // Outdoor: prefer real location + compass solar geometry, fall back to the frame.
        var placement: SunPlacement = .unknown
        var source: SunSource = .image
        var altitude: Double?
        var azimuth: Double?
        var reasonParts: [String] = []

        if let solar, solar.latitude.isFinite, solar.longitude.isFinite {
            let position = SolarMath.position(for: solar)
            altitude = position.altitudeDegrees
            azimuth = position.azimuthDegrees
            source = .location
            if position.altitudeDegrees <= -0.5 {
                placement = .belowHorizon
                reasonParts.append(String(format: "Sun is %.0f° below the horizon", position.altitudeDegrees))
            } else if position.altitudeDegrees > 58 {
                placement = .overhead
                reasonParts.append(String(format: "Sun is %.0f° high", position.altitudeDegrees))
            } else if let heading = solar.headingDegrees {
                let relative = normalizedRelative(azimuth: position.azimuthDegrees, heading: heading)
                if abs(relative) <= 50 {
                    placement = .back
                    reasonParts.append("Sun sits \(Int(abs(relative)))° in front of the camera, behind the subject")
                } else if abs(relative) >= 130 {
                    placement = .front
                    reasonParts.append("Sun is \(Int(abs(relative)))° behind the camera")
                } else if relative > 0 {
                    placement = .sideRight
                    reasonParts.append("Sun is \(Int(abs(relative)))° camera-right at \(Int(position.altitudeDegrees))° altitude")
                } else {
                    placement = .sideLeft
                    reasonParts.append("Sun is \(Int(abs(relative)))° camera-left at \(Int(position.altitudeDegrees))° altitude")
                }
            } else {
                placement = placementFromImage(snapshot)
                reasonParts.append("Location gives solar altitude/azimuth; compass heading unavailable so the side is read from the frame")
            }
        } else {
            placement = placementFromImage(snapshot)
            source = .image
            reasonParts.append("No location reading yet — estimating light direction from the bright side and backlight of the frame")
        }

        // Compare the computed sun side with what the frame shows. A mismatch means
        // the subject is likely in open shade, under a canopy or turned away.
        let detectedSide = composition.brightestSide
        var mismatchNote = ""
        if source == .location, placement == .sideLeft, detectedSide == .right {
            mismatchNote = " The frame is brighter on the right, so you may be in open shade or facing a reflective wall — trust the frame and turn toward the bright side."
        } else if source == .location, placement == .sideRight, detectedSide == .left {
            mismatchNote = " The frame is brighter on the left, so you may be in open shade — trust the frame and turn toward the bright side."
        } else if source == .location, placement == .front, lighting.isBacklit {
            mismatchNote = " The metering says the subject is backlit though, so a building or canopy is blocking the sun behind you — move into the open or use the shade edge."
        } else if source == .location, placement == .back, lighting.isBacklit == false, lighting.condition == .balanced {
            mismatchNote = " The face is still evenly lit, which suggests open shade or a reflector is softening the backlight."
        }

        let lightPoint = overlayPoint(
            for: placement,
            composition: composition,
            altitude: altitude
        )
        let expectedShadowSide = shadowSide(for: placement, composition: composition)
        let harsh = lighting.condition == .harsh
            || lighting.condition == .overexposed
            || (altitude ?? 0) > 55
            || (placement == .overhead)

        let guidance = copy(
            for: placement,
            pose: pose,
            environment: environment,
            composition: composition
        )
        let reason = reasonParts.joined(separator: "; ") + mismatchNote

        return SunInsight(
            placement: placement,
            source: source,
            altitudeDegrees: altitude,
            azimuthDegrees: azimuth,
            overlayPoint: lightPoint,
            shadowSide: expectedShadowSide,
            title: guidance.title,
            instruction: guidance.instruction,
            poseHint: guidance.poseHint,
            reason: reason,
            isHarsh: harsh,
            confidence: source == .location ? (solar?.headingDegrees == nil ? 0.72 : 0.9) : 0.62
        )
    }

    // MARK: - Placement helpers

    static func placementFromImage(_ snapshot: SceneSnapshot) -> SunPlacement {
        if snapshot.lighting.isLowLight && snapshot.surroundings.environment == .night {
            return .belowHorizon
        }
        if snapshot.lighting.isBacklit {
            return .back
        }
        let composition = snapshot.composition
        if snapshot.lighting.condition == .harsh || snapshot.lighting.condition == .overexposed {
            if composition.brightestPoint.y > 0.74 { return .overhead }
        }
        switch composition.brightestSide {
        case .left: return .sideLeft
        case .right: return .sideRight
        case .center:
            if composition.brightestPoint.y > 0.78 { return .overhead }
            if snapshot.lighting.condition == .harsh { return .overhead }
            return .front
        }
    }

    static func overlayPoint(
        for placement: SunPlacement,
        composition: CompositionInfo,
        altitude: Double?
    ) -> CGPoint {
        switch placement {
        case .sideLeft:
            return CGPoint(x: 0.10, y: clamp(0.58 + (altitude ?? 25) / 90.0 * 0.26, 0.58, 0.9))
        case .sideRight:
            return CGPoint(x: 0.90, y: clamp(0.58 + (altitude ?? 25) / 90.0 * 0.26, 0.58, 0.9))
        case .back:
            let bright = composition.brightestPoint
            if bright.y > 0.55 { return clampPoint(bright) }
            return CGPoint(x: 0.5, y: 0.82)
        case .overhead:
            return CGPoint(x: 0.5, y: 0.93)
        case .front:
            return CGPoint(x: 0.5, y: 0.06)
        case .belowHorizon, .indoor:
            return clampPoint(composition.brightestPoint)
        case .unknown:
            return clampPoint(composition.brightestPoint)
        }
    }

    static func shadowSide(for placement: SunPlacement, composition: CompositionInfo) -> OpenSide {
        switch placement {
        case .sideLeft: return .right
        case .sideRight: return .left
        case .indoor, .belowHorizon:
            return opposite(composition.brightestSide)
        case .front, .back, .overhead, .unknown:
            return .center
        }
    }

    static func opposite(_ side: OpenSide) -> OpenSide {
        switch side {
        case .left: return .right
        case .right: return .left
        case .center: return .center
        }
    }

    static func normalizedRelative(azimuth: Double, heading: Double) -> Double {
        var value = azimuth - heading
        while value > 180 { value -= 360 }
        while value < -180 { value += 360 }
        return value
    }

    // MARK: - Copy

    private struct Copy {
        let title: String
        let instruction: String
        let poseHint: String
    }

    private static func copy(
        for placement: SunPlacement,
        pose: PosePreset?,
        environment: EnvironmentKind,
        composition: CompositionInfo
    ) -> Copy {
        let hint = poseHint(for: placement, pose: pose, environment: environment)
        switch placement {
        case .sideLeft, .sideRight:
            let side = placement == .sideLeft ? "left" : "right"
            return Copy(
                title: "Side sun · camera \(side)",
                instruction: "Turn the subject's body 45° into the sun from camera \(side), let the shadow side fall toward the lens, and turn their face \(side) for a catchlight. Keep the sun at about 30-45° to the face.",
                poseHint: hint
            )
        case .back:
            return Copy(
                title: "Backlit · sun behind subject",
                instruction: "Place the sun just behind the subject's shoulder, shoot into the light for a rim glow, and expose for the face (+0.3 to +0.7 EV). Turn the face 30-45° toward the lens so the skin still reads.",
                poseHint: hint
            )
        case .front:
            return Copy(
                title: "Front-lit · sun behind camera",
                instruction: "The sun is behind you, so the light is even but flat. Turn the subject's body 20-30° so the shadow falls slightly to one side, and use a dark or clean background for shape.",
                poseHint: hint
            )
        case .overhead:
            return Copy(
                title: "High sun · move into open shade",
                instruction: "High sun makes harsh raccoon shadows. Step the subject under a tree, awning, arch or doorway — open shade or a natural frame — then angle their face up toward the sky fill.",
                poseHint: hint
            )
        case .belowHorizon:
            return Copy(
                title: "Sun down · use a practical light",
                instruction: "The sun is below the horizon. Find the brightest window, shop sign or street lamp, stand the subject 1-2 steps from it and turn their face toward it for a side-lit portrait.",
                poseHint: hint
            )
        case .indoor:
            return Copy(
                title: "Indoor light · bright side as key",
                instruction: "Indoors there is no sun to chase. Put the brightest window or lamp 45° to the subject's side, turn them into it, and keep the background a stop darker for depth.",
                poseHint: hint
            )
        case .unknown:
            return Copy(
                title: "Reading the light…",
                instruction: "Hold steady while FrameMind reads the bright side and shadows.",
                poseHint: hint
            )
        }
    }

    static func poseHint(for placement: SunPlacement, pose: PosePreset?, environment: EnvironmentKind) -> String {
        if let pose, pose.isDynamic {
            switch pose.motion ?? "" {
            case "spin", "sweep", "hairFlip":
                if placement == .back || placement == .sideLeft || placement == .sideRight {
                    return "Dynamic pose: keep the \(pose.name.lowercased()) moving into the light and shoot a burst so fabric and hair catch the rim."
                }
            case "jump", "run", "dance":
                if placement == .back || placement == .sideLeft || placement == .sideRight {
                    return "Dynamic pose: time the \(pose.name.lowercased()) peak while the limbs cross the lit side, and leave room in the frame for the movement."
                }
            default:
                break
            }
        }
        switch placement {
        case .sideLeft, .sideRight:
            return "Best pose shape: 3/4 turn toward the light — triangle arm, lean or lapel adjust — so one cheek and the jawline catch the key."
        case .back:
            if pose?.poseFamily == .motion {
                return "Great for a backlit burst: spin, cape sweep or hair flip so fabric glows at the edges."
            }
            return "Best pose shape: over-the-shoulder or walking toward camera with the sun behind — keeps the face readable while the rim glows."
        case .front:
            return "Best pose shape: standing or formal poses with a slight body angle — suits a suit adjust, gown line or a symmetric group line."
        case .overhead:
            return "Best pose shape: seated on steps, crouch, or flat-lay overhead angle where lifted faces receive sky fill and strong shadows become graphic."
        case .belowHorizon:
            return "Best pose shape: cafe candid, leaning at a window or mirror selfie — anything that places the face next to the practical light."
        case .indoor:
            return "Best pose shape: lean or seated beside the window, one hand resting on the sill or table, face turned 45° toward the glass."
        case .unknown:
            return "Any relaxed 3/4 turn works while the light is being read."
        }
    }

    // MARK: - Helpers

    private static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
        min(max(value, low), high)
    }

    private static func clampPoint(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: min(max(point.x, 0.06), 0.94),
            y: min(max(point.y, 0.10), 0.92)
        )
    }
}
