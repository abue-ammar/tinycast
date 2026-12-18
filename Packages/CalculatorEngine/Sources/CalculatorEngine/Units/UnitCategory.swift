import Foundation

enum UnitCategory: String, CaseIterable, Sendable {
    case length, weight, temperature, time, area, volume, digitalStorage
    case angle, speed, pressure, dataRate, acceleration, force, energy, power, frequency
    case electricCurrent, voltage, resistance, electricCharge, volumeFlow
    case capacitance, inductance, conductance, magneticFlux, magneticFluxDensity, torque, substance
    case fuelEconomy, fuelConsumption
    case pixels, pixelArea, pixelDensity, compound

    var displayName: String {
        switch self {
        case .length: return String(localized: "Length", bundle: .module)
        case .weight: return String(localized: "Weight", bundle: .module)
        case .temperature: return String(localized: "Temperature", bundle: .module)
        case .time: return String(localized: "unit-category-time", defaultValue: "Time", bundle: .module)
        case .area: return String(localized: "Area", bundle: .module)
        case .volume: return String(localized: "Volume", bundle: .module)
        case .digitalStorage: return String(localized: "Digital Storage", bundle: .module)
        case .angle: return String(localized: "Angle", bundle: .module)
        case .speed: return String(localized: "Speed", bundle: .module)
        case .pressure: return String(localized: "Pressure", bundle: .module)
        case .dataRate: return String(localized: "Data Transfer Rate", bundle: .module)
        case .acceleration: return String(localized: "Acceleration", bundle: .module)
        case .force: return String(localized: "Force", bundle: .module)
        case .energy: return String(localized: "Energy", bundle: .module)
        case .power: return String(localized: "Power", bundle: .module)
        case .frequency: return String(localized: "Frequency", bundle: .module)
        case .electricCurrent: return String(localized: "Electric Current", bundle: .module)
        case .voltage: return String(localized: "Voltage", bundle: .module)
        case .resistance: return String(localized: "Resistance", bundle: .module)
        case .electricCharge: return String(localized: "Electric Charge", bundle: .module)
        case .volumeFlow: return String(localized: "Volume Flow Rate", bundle: .module)
        case .capacitance: return String(localized: "Capacitance", bundle: .module)
        case .inductance: return String(localized: "Inductance", bundle: .module)
        case .conductance: return String(localized: "Conductance", bundle: .module)
        case .magneticFlux: return String(localized: "Magnetic Flux", bundle: .module)
        case .magneticFluxDensity: return String(localized: "Magnetic Flux Density", bundle: .module)
        case .torque: return String(localized: "Torque", bundle: .module)
        case .substance: return String(localized: "Amount of Substance", bundle: .module)
        case .fuelEconomy: return String(localized: "Fuel Economy", bundle: .module)
        case .fuelConsumption: return String(localized: "Fuel Consumption", bundle: .module)
        case .compound: return String(localized: "Compound Units", bundle: .module)
        case .pixels: return String(localized: "Pixels", bundle: .module)
        case .pixelArea: return String(localized: "Pixel Area", bundle: .module)
        case .pixelDensity: return String(localized: "Pixel Density", bundle: .module)
        }
    }

    var dimension: CalcDimension? {
        switch self {
        case .length: return CalcDimension(length: 1)
        case .weight: return CalcDimension(mass: 1)
        case .time: return CalcDimension(time: 1)
        case .area: return CalcDimension(length: 2)
        case .volume: return CalcDimension(length: 3)
        case .digitalStorage: return CalcDimension(data: 1)
        case .speed: return CalcDimension(length: 1, time: -1)
        case .pressure: return CalcDimension(length: -1, mass: 1, time: -2)
        case .dataRate: return CalcDimension(time: -1, data: 1)
        case .acceleration: return CalcDimension(length: 1, time: -2)
        case .force: return CalcDimension(length: 1, mass: 1, time: -2)
        case .energy: return CalcDimension(length: 2, mass: 1, time: -2)
        case .power: return CalcDimension(length: 2, mass: 1, time: -3)
        case .frequency: return CalcDimension(time: -1)
        case .electricCurrent: return CalcDimension(electricCurrent: 1)
        case .voltage: return CalcDimension(length: 2, mass: 1, time: -3, electricCurrent: -1)
        case .resistance: return CalcDimension(length: 2, mass: 1, time: -3, electricCurrent: -2)
        case .electricCharge: return CalcDimension(time: 1, electricCurrent: 1)
        case .volumeFlow: return CalcDimension(length: 3, time: -1)
        case .capacitance: return CalcDimension(length: -2, mass: -1, time: 4, electricCurrent: 2)
        case .inductance: return CalcDimension(length: 2, mass: 1, time: -2, electricCurrent: -2)
        case .conductance: return CalcDimension(length: -2, mass: -1, time: 3, electricCurrent: 2)
        case .magneticFlux: return CalcDimension(length: 2, mass: 1, time: -2, electricCurrent: -1)
        case .magneticFluxDensity: return CalcDimension(mass: 1, time: -2, electricCurrent: -1)
        case .torque: return CalcDimension(length: 2, mass: 1, time: -2)
        case .substance: return CalcDimension(substance: 1)
        case .fuelEconomy: return CalcDimension(length: -2)
        case .fuelConsumption: return CalcDimension(length: 2)
        case .pixels: return CalcDimension(pixels: 1)
        case .pixelArea: return CalcDimension(pixels: 2)
        case .pixelDensity: return CalcDimension(length: -1, pixels: 1)
        case .temperature, .angle, .compound: return nil
        }
    }
}
