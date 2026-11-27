# Offline reference only. No recording or playback. Query EXACT native centres.
# Command-line paths must be absolute (provided by compare_praat.py).
form: "Voice Lab offline reference"
    sentence: "Input wav", "input.wav"
    sentence: "Native csv", "frames.csv"
    positive: "Ceiling", "5000"
    positive: "Maximum formants", "6"
    positive: "Window ms", "50"
endform

sound = Read from file: input_wav$
formant = To Formant (burg): 0.020, maximum_formants, ceiling, window_ms / 2000, 50
selectObject: sound
pitch = To Pitch (raw autocorrelation): 0.020, 65, 600, 15, "off", 0.03, 0.45, 0.01, 0.35, 0.14
table = Read Table from comma-separated file: native_csv$
rows = Get number of rows
writeInfoLine: "timestamp_s,f0_hz,f1_hz,f2_hz,f3_hz,f4_hz,f5_hz,f6_hz,f7_hz,f8_hz,f9_hz,b1_hz,b2_hz,b3_hz,b4_hz,b5_hz,b6_hz,b7_hz,b8_hz,b9_hz,lpc_timestamp_s"
for row from 1 to rows
    selectObject: table
    time = Get value: row, "timestamp_s"
    lpc_time = Get value: row, "lpc_timestamp_s"
    selectObject: pitch
    f0 = Get value at time: time, "Hertz", "Linear"
    line$ = fixed$(time, 6) + "," + string$(f0)
    selectObject: formant
    for candidate from 1 to 9
        frequency = Get value at time: candidate, lpc_time, "Hertz", "Linear"
        line$ = line$ + "," + string$(frequency)
    endfor
    for candidate from 1 to 9
        bandwidth = Get bandwidth at time: candidate, lpc_time, "Hertz", "Linear"
        line$ = line$ + "," + string$(bandwidth)
    endfor
    # Undefined values remain explicitly missing, never interpolated by Python.
    appendInfoLine: line$, ",", fixed$(lpc_time, 6)
endfor
removeObject: sound, formant, pitch, table
