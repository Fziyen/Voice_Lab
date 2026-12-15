// Values from src/voice_dsp.h, shared by the FFI and WebAssembly engines.
// test/constants_test.dart checks them against the generated FFI bindings.

const vdSilence = 1;
const vdClipped = 4;
const vdFormantsUnavailable = 8;
const vdNoisy = 32;
const vdLpcSignalGate = 1;
const vdLpcLowEnergy = 2;
const vdLpcUnstable = 3;
const vdLpcResidual = 4;
const vdLpcNoTriple = 5;
const vdLpcReady = 6;
const vdPhonationH1H2 = 1;
const vdPhonationTilt = 2;
const vdPhonationCpp = 4;
