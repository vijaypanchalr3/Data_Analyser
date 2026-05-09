function [t, X, Y] = read_lockin_xy_6210(fs, duration, vRange)
% Read Lock-in X and Y using NI USB-6210
% AI1 -> X, AI3 -> Y
%
% fs       : sampling rate (Hz)
% duration : acquisition time (s)
% vRange   : input range, e.g. [-1 1] or [-10 10]

arguments
    fs (1,1) double {mustBePositive}
    duration (1,1) double {mustBePositive}
    vRange (1,2) double = [-10 10]
end

% Create DAQ
dq = daq("ni");

% Add channels (AI1 = X, AI3 = Y)
chX = addinput(dq, "Dev1", "ai1", "Voltage");
chY = addinput(dq, "Dev1", "ai3", "Voltage");

% Critical for noise: Differential mode
chX.TerminalConfig = "Differential";
chY.TerminalConfig = "Differential";

% Voltage range
chX.Range = vRange;
chY.Range = vRange;

% Sampling rate
dq.Rate = fs;

% Number of scans
nScans = round(fs * duration);

% Acquire
data = read(dq, nScans, "OutputFormat", "Matrix");

% Time vector
t = (0:nScans-1)'/fs;

% Split channels
X = data(:,1);
Y = data(:,2);

end

fs = 5000;          % 5 kHz sampling
duration = 10;      % 10 seconds
range = [-2 2];     % lock-in output range

[t, X, Y] = read_lockin_xy_6210(fs, duration, range);

plot(t, X); hold on; plot(t, Y);
legend('X','Y');
xlabel('Time (s)');
ylabel('Voltage (V)');