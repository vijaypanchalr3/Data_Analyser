classdef PSDC_GUI < matlab.apps.AppBase

    % PSDC_GUI.mlapp  —  1/f Noise Measurement & Analysis System
    % NI USB-6210 · Lock-in amplifier (X = in-phase, Y = quadrature)
    %
    % Pipeline:
    %   1. Acquisition   — NI USB-6210 via Data Acquisition Toolbox
    %   2. Decimation    — 3-stage Kaiser-windowed FIR filter
    %   3. Analysis      — Sxx, Syy, Srr, Sφφ, cross-spectrum, coherence,
    %                      f·Sxx, integrated noise, 1/f slope fit,
    %                      Hooge parameter, auto phase correction
    %
    % Requires: MATLAB R2019b+, Data Acquisition Toolbox, NI-DAQmx driver

    % =====================================================================
    %  UI component declarations
    % =====================================================================
    properties (Access = public)
        UIFigure            matlab.ui.Figure
        TabGroup            matlab.ui.container.TabGroup
        Tab1_Acquire        matlab.ui.container.Tab
        Tab2_Decimate       matlab.ui.container.Tab
        Tab3_Analysis       matlab.ui.container.Tab
        Tab4_Plot           matlab.ui.container.Tab
        Tab5_Gauss          matlab.ui.container.Tab

        % Tab 1
        fld_N               matlab.ui.control.NumericEditField
        fld_Gain            matlab.ui.control.NumericEditField
        fld_Rate            matlab.ui.control.NumericEditField
        fld_Vmax            matlab.ui.control.NumericEditField
        fld_DevName         matlab.ui.control.EditField
        fld_ChX             matlab.ui.control.EditField
        fld_ChY             matlab.ui.control.EditField
        dd_TermConfig       matlab.ui.control.DropDown
        btn_Acquire         matlab.ui.control.Button
        lbl_AcqStatus       matlab.ui.control.Label
        chk_SimMode         matlab.ui.control.CheckBox
        fld_SimAlpha        matlab.ui.control.NumericEditField
        fld_SimNoiseAmp     matlab.ui.control.NumericEditField
        fld_SimCarrier      matlab.ui.control.NumericEditField
        fld_SimPhase        matlab.ui.control.NumericEditField
        pnl_Sim             matlab.ui.container.Panel

        % Tab 2
        fld_DecFactor       matlab.ui.control.NumericEditField
        btn_Decimate        matlab.ui.control.Button
        lbl_DecStatus       matlab.ui.control.Label
        txt_DecInfo         matlab.ui.control.TextArea

        % Tab 3
        fld_Mmax            matlab.ui.control.NumericEditField
        fld_Tcnst           matlab.ui.control.NumericEditField
        fld_RollOrder       matlab.ui.control.NumericEditField
        fld_FcorrMax        matlab.ui.control.NumericEditField
        fld_Vbias           matlab.ui.control.NumericEditField
        fld_Outfile         matlab.ui.control.EditField
        chk_PhaseCorr       matlab.ui.control.CheckBox
        btn_Analyse         matlab.ui.control.Button
        lbl_AnalStatus      matlab.ui.control.Label
        txt_Results         matlab.ui.control.TextArea

        % Tab 4
        dd_PlotType         matlab.ui.control.DropDown
        ax_Main             matlab.ui.control.UIAxes
        ax_Sub              matlab.ui.control.UIAxes
        chk_LogX            matlab.ui.control.CheckBox
        chk_LogY            matlab.ui.control.CheckBox
        btn_Plot            matlab.ui.control.Button
        btn_SaveFig         matlab.ui.control.Button

        % Shared
        pnl_Log             matlab.ui.container.Panel
        txt_Log             matlab.ui.control.TextArea
        btn_ClearLog        matlab.ui.control.Button
        btn_RunAll          matlab.ui.control.Button

        % Tab 5 — Gaussianity
        dd_GaussChannel     matlab.ui.control.DropDown
        fld_NBins           matlab.ui.control.NumericEditField
        fld_BackgroundPct   matlab.ui.control.NumericEditField
        btn_RunGauss        matlab.ui.control.Button
        lbl_GaussStatus     matlab.ui.control.Label
        ax_Hist             matlab.ui.control.UIAxes
        ax_QQ               matlab.ui.control.UIAxes
        ax_TimeSeries       matlab.ui.control.UIAxes
        txt_GaussResults    matlab.ui.control.TextArea

        % Tab 6 — Second spectrum
        Tab6_S2             matlab.ui.container.Tab
        dd_S2Channel        matlab.ui.control.DropDown
        fld_S2Nsegs         matlab.ui.control.NumericEditField
        fld_S2BW            matlab.ui.control.NumericEditField
        fld_S2Fref1         matlab.ui.control.NumericEditField
        fld_S2Fref2         matlab.ui.control.NumericEditField
        fld_S2Fref3         matlab.ui.control.NumericEditField
        fld_S2Fref4         matlab.ui.control.NumericEditField
        btn_RunS2           matlab.ui.control.Button
        lbl_S2Status        matlab.ui.control.Label
        ax_S2Main           matlab.ui.control.UIAxes
        ax_S2Power          matlab.ui.control.UIAxes
        txt_S2Results       matlab.ui.control.TextArea
    end

    properties (Access = private)
        sampling_rate   double  = 1000

        % Pipeline state machine (replaces three boolean flags)
        % Values: "idle" | "acquired" | "decimated" | "analysed"
        State           string  = "idle"

        % In-memory data store — replaces intermediate files x, y, tmp2, tmp3
        % raw_X/Y  : data directly from ADC (before decimation)
        % dec_X/Y  : data after all three decimation stages
        data            struct  = struct('raw_X',[],'raw_Y',[],'dec_X',[],'dec_Y',[])

        results         struct  = struct()

        % Circular log buffer limit
        LOG_MAX_LINES   double  = 500
    end

    % =====================================================================
    %  UI construction
    % =====================================================================
    methods (Access = private)

        function createComponents(app)
            app.UIFigure = uifigure('Visible','off');
            app.UIFigure.Position = [80 60 820 750];
            app.UIFigure.Name = 'PSDC — 1/f Noise Measurement System';

            app.btn_RunAll = uibutton(app.UIFigure,'push', ...
                'Text','Run All Stages', ...
                'Position',[658 716 148 28], ...
                'FontWeight','bold', ...
                'BackgroundColor',[0.18 0.45 0.76], ...
                'FontColor',[1 1 1], ...
                'ButtonPushedFcn',@(~,~)app.runAll());

            app.TabGroup = uitabgroup(app.UIFigure,'Position',[8 112 804 600]);
            app.Tab1_Acquire  = uitab(app.TabGroup,'Title','1  Acquisition');
            app.Tab2_Decimate = uitab(app.TabGroup,'Title','2  Decimation');
            app.Tab3_Analysis = uitab(app.TabGroup,'Title','3  Analysis');
            app.Tab4_Plot     = uitab(app.TabGroup,'Title','4  Plot');
            app.Tab5_Gauss    = uitab(app.TabGroup,'Title','5  Gaussianity');
            app.Tab6_S2       = uitab(app.TabGroup,'Title','6  Second Spectrum');

            app.buildTab1();
            app.buildTab2();
            app.buildTab3();
            app.buildTab4();
            app.buildTab5();
            app.buildTab6();
            app.buildLogPanel();
            app.UIFigure.Visible = 'on';
        end

        % ----- Tab 1 -----
        function buildTab1(app)
            t = app.Tab1_Acquire;
            uilabel(t,'Text','NI USB-6210 — Acquisition parameters', ...
                'Position',[16 545 420 22],'FontWeight','bold','FontSize',13);

            rows = {'No. of samples (N)',1000,'fld_N'; ...
                    'Amplifier gain',1,'fld_Gain'; ...
                    'Sampling rate (Hz)',1000,'fld_Rate'; ...
                    'Max X-channel voltage (V)',5,'fld_Vmax'};
            yy=[505 464 423 382];
            for k=1:4
                uilabel(t,'Text',rows{k,1},'Position',[16 yy(k) 240 22], ...
                    'HorizontalAlignment','right');
                app.(rows{k,3})=uieditfield(t,'numeric','Value',rows{k,2}, ...
                    'Position',[264 yy(k) 110 22]);
            end
            % Enforce hardware rate limit directly in the UI field
            app.fld_Rate.Limits = [1 125000];
            app.fld_N.Limits    = [1 Inf];
            app.fld_Gain.Limits = [1e-6 Inf];

            uilabel(t,'Text','Hardware settings','Position',[16 340 240 22], ...
                'FontWeight','bold');
            hw={'Device name','Dev1','fld_DevName'; ...
                'X channel  (in-phase)','ai0','fld_ChX'; ...
                'Y channel  (quadrature)','ai1','fld_ChY'};
            yy2=[310 274 238];
            for k=1:3
                uilabel(t,'Text',hw{k,1},'Position',[16 yy2(k) 240 22], ...
                    'HorizontalAlignment','right');
                app.(hw{k,3})=uieditfield(t,'text','Value',hw{k,2}, ...
                    'Position',[264 yy2(k) 120 22]);
            end
            uilabel(t,'Text','Terminal config','Position',[16 202 240 22], ...
                'HorizontalAlignment','right');
            app.dd_TermConfig=uidropdown(t, ...
                'Items',{'Differential','SingleEnded','NonReferencedSingleEnded'}, ...
                'Value','Differential','Position',[264 202 200 22]);

            app.btn_Acquire=uibutton(t,'push','Text','Start Acquisition', ...
                'Position',[16 150 160 30], ...
                'ButtonPushedFcn',@(~,~)app.runAcquisition());
            app.lbl_AcqStatus=uilabel(t,'Text','Ready', ...
                'Position',[184 150 450 30],'FontColor',[0.4 0.4 0.4]);

            uilabel(t,'Text', ...
                'NOTE: An external analog anti-aliasing filter at f_s/2 must be in place before the ADC inputs.', ...
                'Position',[16 108 500 36],'FontColor',[0.55 0.38 0.0],'WordWrap','on');

            % ---- Simulation mode panel ----
            app.pnl_Sim = uipanel(t,'Title','Simulation mode  (no hardware required)', ...
                'Position',[430 60 356 480],'FontWeight','bold');
            p = app.pnl_Sim;

            app.chk_SimMode = uicheckbox(p, ...
                'Text','Enable simulation mode', ...
                'Value',false, ...
                'Position',[10 430 260 22], ...
                'FontWeight','bold', ...
                'FontColor',[0.0 0.45 0.0], ...
                'ValueChangedFcn',@(~,~)app.toggleSimPanel());

            uilabel(p,'Text', ...
                ['Generates synthetic lock-in data with 1/f noise ' ...
                 'riding on a carrier. Use this to test the full ' ...
                 'pipeline without the DAQ hardware connected.'], ...
                'Position',[10 358 330 68],'FontSize',11, ...
                'FontColor',[0.35 0.35 0.35],'WordWrap','on');

            simrows = { ...
                '1/f spectral slope  α',       1.0,   'fld_SimAlpha'; ...
                'Noise amplitude  (V)',         0.01,  'fld_SimNoiseAmp'; ...
                'Carrier frequency  (Hz)',      100,   'fld_SimCarrier'; ...
                'Lock-in phase offset  (deg)',  15,    'fld_SimPhase'};
            yy3=[318 278 238 198];
            for k=1:4
                uilabel(p,'Text',simrows{k,1},'Position',[10 yy3(k) 210 22], ...
                    'HorizontalAlignment','right','FontSize',11);
                app.(simrows{k,3})=uieditfield(p,'numeric', ...
                    'Value',simrows{k,2}, ...
                    'Position',[228 yy3(k) 90 22], ...
                    'Enable','off');
            end

            uilabel(p,'Text', ...
                ['Signal model:  X(t) = [1 + noise(t)] cos(φ₀)' char(10) ...
                 '               Y(t) = [1 + noise(t)] sin(φ₀)' char(10) ...
                 'where noise(t) is coloured with S ∝ f^{-α}' char(10) ...
                 'plus white ADC noise at -80 dB.'], ...
                'Position',[10 20 330 130],'FontSize',10, ...
                'FontName','Courier New','FontColor',[0.4 0.4 0.4], ...
                'WordWrap','on');
        end

        function toggleSimPanel(app)
            % Enable/disable sim parameter fields and grey hardware fields
            on_off_sim  = 'on';
            on_off_hw   = 'on';
            if ~app.chk_SimMode.Value
                on_off_sim = 'off';
            else
                on_off_hw  = 'off';
            end
            app.fld_SimAlpha.Enable    = on_off_sim;
            app.fld_SimNoiseAmp.Enable = on_off_sim;
            app.fld_SimCarrier.Enable  = on_off_sim;
            app.fld_SimPhase.Enable    = on_off_sim;
            app.fld_DevName.Enable     = on_off_hw;
            app.fld_ChX.Enable         = on_off_hw;
            app.fld_ChY.Enable         = on_off_hw;
            app.dd_TermConfig.Enable   = on_off_hw;
        end

        % ----- Tab 2 -----
        function buildTab2(app)
            t = app.Tab2_Decimate;
            uilabel(t,'Text','3-stage Kaiser FIR decimation filter', ...
                'Position',[16 545 420 22],'FontWeight','bold','FontSize',13);
            uilabel(t,'Text','Decimation factor','Position',[16 505 240 22], ...
                'HorizontalAlignment','right');
            app.fld_DecFactor=uieditfield(t,'numeric','Value',10, ...
                'Position',[264 505 100 22],'Limits',[2 Inf], ...
                'RoundFractionalValues',true);
            app.btn_Decimate=uibutton(t,'push','Text','Run Decimation', ...
                'Position',[16 462 160 30], ...
                'ButtonPushedFcn',@(~,~)app.runDecimation());
            app.lbl_DecStatus=uilabel(t,'Text','Waiting for acquisition...', ...
                'Position',[184 462 440 30],'FontColor',[0.4 0.4 0.4]);
            uilabel(t,'Text','Filter design info','Position',[16 422 240 22], ...
                'FontWeight','bold');
            app.txt_DecInfo=uitextarea(t,'Position',[16 40 780 376], ...
                'Editable',false,'FontName','Courier New','FontSize',11, ...
                'Value',{'Run decimation to see filter details.'});
        end

        % ----- Tab 3 -----
        function buildTab3(app)
            t = app.Tab3_Analysis;
            uilabel(t,'Text','Spectral analysis — X = in-phase, Y = quadrature', ...
                'Position',[16 545 600 22],'FontWeight','bold','FontSize',13);

            % Left: spectrum parameters
            uilabel(t,'Text','Spectrum parameters','Position',[16 514 280 20], ...
                'FontWeight','bold');
            lp={'Max spectrum length (mmax)',256,'fld_Mmax'; ...
                'Lock-in time constant τ (s)',0.001,'fld_Tcnst'; ...
                'Lock-in roll-off order',4,'fld_RollOrder'; ...
                'Roll-off correction max f (Hz)',0,'fld_FcorrMax'};
            yy=[486 450 414 378];
            for k=1:4
                uilabel(t,'Text',lp{k,1},'Position',[16 yy(k) 278 22], ...
                    'HorizontalAlignment','right');
                app.(lp{k,3})=uieditfield(t,'numeric','Value',lp{k,2}, ...
                    'Position',[302 yy(k) 110 22]);
            end
            uilabel(t,'Text','(0 = correct all frequencies)', ...
                'Position',[418 378 260 22],'FontColor',[0.5 0.5 0.5],'FontSize',11);

            % Right: normalization
            uilabel(t,'Text','Normalization','Position',[500 514 240 20], ...
                'FontWeight','bold');
            uilabel(t,'Text','Bias voltage V_{bias} (V)', ...
                'Position',[500 486 220 22],'HorizontalAlignment','right');
            app.fld_Vbias=uieditfield(t,'numeric','Value',1.0, ...
                'Position',[728 486 60 22]);
            uilabel(t,'Text','Used for 1/V² normalization and Hooge parameter.', ...
                'Position',[500 460 286 36],'FontColor',[0.5 0.5 0.5], ...
                'FontSize',11,'WordWrap','on');

            % Phase correction
            app.chk_PhaseCorr=uicheckbox(t, ...
                'Text','Auto phase correction  (rotate XY so all signal is in X)', ...
                'Value',true,'Position',[16 338 580 22]);

            % Output file + run button
            uilabel(t,'Text','Output filename','Position',[16 302 278 22], ...
                'HorizontalAlignment','right');
            app.fld_Outfile=uieditfield(t,'text','Value','noise_analysis.txt', ...
                'Position',[302 302 240 22]);
            app.btn_Analyse=uibutton(t,'push','Text','Run Analysis', ...
                'Position',[16 260 160 30], ...
                'ButtonPushedFcn',@(~,~)app.runAnalysis());
            app.lbl_AnalStatus=uilabel(t,'Text','Waiting for decimation...', ...
                'Position',[184 260 450 30],'FontColor',[0.4 0.4 0.4]);

            uilabel(t,'Text','Results summary','Position',[16 228 240 22], ...
                'FontWeight','bold');
            app.txt_Results=uitextarea(t,'Position',[16 40 780 182], ...
                'Editable',false,'FontName','Courier New','FontSize',11, ...
                'Value',{'Run analysis to see results.'});
        end

        % ----- Tab 4 -----
        function buildTab4(app)
            t = app.Tab4_Plot;
            uilabel(t,'Text','Plot:','Position',[16 548 36 24]);
            app.dd_PlotType=uidropdown(t,'Items',{ ...
                'Sxx & Syy  —  PSD', ...
                'Srr & Sφφ  —  amplitude & phase noise', ...
                'f · Sxx  —  1/f deviation check', ...
                'f · Srr  —  1/f deviation (amplitude)', ...
                'Cross-spectrum |Sxy| & coherence', ...
                '(1/V²) ∫Sxx df  —  integrated noise'}, ...
                'Value','Sxx & Syy  —  PSD', ...
                'Position',[56 546 340 26], ...
                'ValueChangedFcn',@(~,~)app.plotResults());
            app.chk_LogX=uicheckbox(t,'Text','Log f','Value',true, ...
                'Position',[406 550 70 20], ...
                'ValueChangedFcn',@(~,~)app.plotResults());
            app.chk_LogY=uicheckbox(t,'Text','Log S','Value',true, ...
                'Position',[480 550 70 20], ...
                'ValueChangedFcn',@(~,~)app.plotResults());
            app.btn_Plot=uibutton(t,'push','Text','Refresh', ...
                'Position',[556 544 70 28], ...
                'ButtonPushedFcn',@(~,~)app.plotResults());
            app.btn_SaveFig=uibutton(t,'push','Text','Save...', ...
                'Position',[632 544 70 28], ...
                'ButtonPushedFcn',@(~,~)app.saveFigure());

            % Two stacked axes
            app.ax_Main=uiaxes(t,'Position',[16 292 780 248]);
            grid(app.ax_Main,'on');
            app.ax_Sub=uiaxes(t,'Position',[16 38 780 242]);
            grid(app.ax_Sub,'on');
        end

        % ----- Log panel -----
        function buildLogPanel(app)
            app.pnl_Log=uipanel(app.UIFigure,'Title','Log', ...
                'Position',[8 8 804 98]);
            app.txt_Log=uitextarea(app.pnl_Log,'Position',[4 4 726 70], ...
                'Editable',false,'FontName','Courier New','FontSize',10, ...
                'Value',{'PSDC 1/f noise system ready.'});
            app.btn_ClearLog=uibutton(app.pnl_Log,'push','Text','Clear', ...
                'Position',[736 32 56 28], ...
                'ButtonPushedFcn',@(~,~)app.clearLog());
        end

        % ----- Tab 5 — Gaussianity -----
        function buildTab5(app)
            t = app.Tab5_Gauss;
            uilabel(t,'Text','Gaussianity of noise time series', ...
                'Position',[16 545 500 22],'FontWeight','bold','FontSize',13);
            uilabel(t,'Text', ...
                ['The carrier background is removed by zeroing the lowest ' ...
                 'background_pct% of FFT bins by amplitude (dominant low-f background), ' ...
                 'then IFFT gives the residual noise. Statistics are computed on R(t) = √(X²+Y²).'], ...
                'Position',[16 508 780 34],'FontSize',11, ...
                'FontColor',[0.35 0.35 0.35],'WordWrap','on');

            % Controls row
            uilabel(t,'Text','Channel:','Position',[16 472 70 22]);
            app.dd_GaussChannel = uidropdown(t, ...
                'Items',{'R  (amplitude)','X  (in-phase)','Y  (quadrature)'}, ...
                'Value','R  (amplitude)', ...
                'Position',[90 470 170 24]);

            uilabel(t,'Text','Histogram bins:','Position',[274 472 110 22]);
            app.fld_NBins = uieditfield(t,'numeric','Value',100, ...
                'Position',[390 470 60 24],'Limits',[10 2000], ...
                'RoundFractionalValues',true);

            uilabel(t,'Text','Background removal (% of bins):','Position',[464 472 220 22]);
            app.fld_BackgroundPct = uieditfield(t,'numeric','Value',1.0, ...
                'Position',[690 470 60 24],'Limits',[0 50]);

            app.btn_RunGauss = uibutton(t,'push','Text','Run Gaussianity Test', ...
                'Position',[16 434 180 28], ...
                'FontWeight','bold', ...
                'ButtonPushedFcn',@(~,~)app.runGaussianity());
            app.lbl_GaussStatus = uilabel(t,'Text','Run analysis first (Tab 3).', ...
                'Position',[204 434 450 28],'FontColor',[0.4 0.4 0.4]);

            % Three plots: time series (top), histogram (bottom-left), Q-Q (bottom-right)
            app.ax_TimeSeries = uiaxes(t,'Position',[16 308 780 118]);
            xlabel(app.ax_TimeSeries,'Sample'); ylabel(app.ax_TimeSeries,'Amplitude (V)');
            title(app.ax_TimeSeries,'Noise residual time series'); grid(app.ax_TimeSeries,'on');

            app.ax_Hist = uiaxes(t,'Position',[16 156 470 144]);
            xlabel(app.ax_Hist,'Residual (V)'); ylabel(app.ax_Hist,'Probability density');
            title(app.ax_Hist,'Histogram vs Gaussian fit'); grid(app.ax_Hist,'on');

            app.ax_QQ = uiaxes(t,'Position',[500 156 296 144]);
            xlabel(app.ax_QQ,'Theoretical quantiles'); ylabel(app.ax_QQ,'Sample quantiles');
            title(app.ax_QQ,'Normal Q-Q plot'); grid(app.ax_QQ,'on');

            % Results text area
            app.txt_GaussResults = uitextarea(t,'Position',[16 40 780 108], ...
                'Editable',false,'FontName','Courier New','FontSize',11, ...
                'Value',{'Run Gaussianity test to see statistics.'});
        end

        % ----- Tab 6 — Second Spectrum -----
        function buildTab6(app)
            t = app.Tab6_S2;
            uilabel(t,'Text','Second spectrum  S⁽²⁾(f, f_ref)', ...
                'Position',[16 545 400 22],'FontWeight','bold','FontSize',13);
            uilabel(t,'Text', ...
                ['Divides the time series into K segments, computes bandpass ' ...
                 'power P_k(f_ref) in each segment, then takes the PSD of the ' ...
                 'P_k sequence. Flat S⁽²⁾ = Gaussian stationary 1/f noise. ' ...
                 '1/f² S⁽²⁾ = single dominant fluctuator.'], ...
                'Position',[16 508 780 34],'FontSize',11, ...
                'FontColor',[0.35 0.35 0.35],'WordWrap','on');

            % Controls — row 1
            uilabel(t,'Text','Channel:','Position',[16 474 62 22]);
            app.dd_S2Channel = uidropdown(t, ...
                'Items',{'R  (amplitude)','X  (in-phase)','Y  (quadrature)'}, ...
                'Value','R  (amplitude)', ...
                'Position',[82 472 168 24]);

            uilabel(t,'Text','No. of segments K:','Position',[264 474 134 22]);
            app.fld_S2Nsegs = uieditfield(t,'numeric','Value',64, ...
                'Position',[402 472 70 24],'Limits',[8 4096], ...
                'RoundFractionalValues',true);

            uilabel(t,'Text','Bandpass width Δf (Hz):','Position',[488 474 160 22]);
            app.fld_S2BW = uieditfield(t,'numeric','Value',0, ...
                'Position',[652 472 80 24],'Limits',[0 Inf]);
            uilabel(t,'Text','(0 = auto: fs/K)','Position',[738 474 56 22], ...
                'FontSize',10,'FontColor',[0.5 0.5 0.5]);

            % Controls — row 2: reference frequencies
            uilabel(t,'Text','Reference frequencies f_ref (Hz):', ...
                'Position',[16 442 240 22],'FontWeight','bold');
            fref_defaults = [1 5 10 50];
            fref_fields   = {'fld_S2Fref1','fld_S2Fref2','fld_S2Fref3','fld_S2Fref4'};
            xpos = [260 370 480 590];
            for k = 1:4
                uilabel(t,'Text',sprintf('f%d:',k),'Position',[xpos(k)-24 442 22 22]);
                app.(fref_fields{k}) = uieditfield(t,'numeric', ...
                    'Value',fref_defaults(k), ...
                    'Position',[xpos(k) 442 80 22]);
            end

            app.btn_RunS2 = uibutton(t,'push','Text','Compute Second Spectrum', ...
                'Position',[16 406 210 28],'FontWeight','bold', ...
                'ButtonPushedFcn',@(~,~)app.runSecondSpectrum());
            app.lbl_S2Status = uilabel(t,'Text','Run analysis first (Tab 3).', ...
                'Position',[234 406 460 28],'FontColor',[0.4 0.4 0.4]);

            % Main plot: S2 vs f for all f_ref (top)
            app.ax_S2Main = uiaxes(t,'Position',[16 222 780 176]);
            xlabel(app.ax_S2Main,'Frequency (Hz)');
            ylabel(app.ax_S2Main,'S^{(2)}(f,  f_{ref})');
            title(app.ax_S2Main,'Second spectrum — S^{(2)} vs f for each f_{ref}');
            grid(app.ax_S2Main,'on');
            app.ax_S2Main.XScale = 'log'; app.ax_S2Main.YScale = 'log';

            % Sub plot: bandpass power time series P_k for each f_ref (bottom-left/right)
            app.ax_S2Power = uiaxes(t,'Position',[16 118 780 96]);
            xlabel(app.ax_S2Power,'Segment index k');
            ylabel(app.ax_S2Power,'P_k  (V²)');
            title(app.ax_S2Power,'Bandpass power time series  P_k(f_{ref})');
            grid(app.ax_S2Power,'on');

            % Results
            app.txt_S2Results = uitextarea(t,'Position',[16 18 780 92], ...
                'Editable',false,'FontName','Courier New','FontSize',11, ...
                'Value',{'Compute second spectrum to see results.'});
        end
    end

    % =====================================================================
    %  Pipeline callbacks
    % =====================================================================
    methods (Access = private)

        function runAll(app)
            app.runAcquisition();
            if app.State ~= "acquired" && app.State ~= "decimated" && app.State ~= "analysed"
                return;
            end
            app.runDecimation();
            if app.State ~= "decimated" && app.State ~= "analysed", return; end
            app.runAnalysis();
            if app.State ~= "analysed", return; end
            app.plotResults();
            app.TabGroup.SelectedTab = app.Tab4_Plot;
        end

        % ------------------------------------------------------------------
        function runAcquisition(app)
            app.State = "idle";
            app.updateButtons();
            N    = app.fld_N.Value;
            rate = app.fld_Rate.Value;

            if app.chk_SimMode.Value
                app.setStatus(app.lbl_AcqStatus,'Simulating...','blue'); drawnow;
                app.log('--- Simulation mode acquisition ---');
                try
                    [dx, dy] = simulate_data_psdc( ...
                        N, rate, ...
                        app.fld_SimAlpha.Value, ...
                        app.fld_SimNoiseAmp.Value, ...
                        app.fld_SimCarrier.Value, ...
                        app.fld_SimPhase.Value, ...
                        app.fld_Gain.Value, ...
                        @app.log);
                    app.data.raw_X = dx;
                    app.data.raw_Y = dy;
                    app.sampling_rate = rate;
                    app.State = "acquired";
                    app.setStatus(app.lbl_AcqStatus, ...
                        sprintf('[SIM] Done — %d samples @ %.4g Hz', N+1, rate),'green');
                    app.log(sprintf('[SIM] %d samples, %.4g Hz. Data in memory.', N+1, rate));
                    beep();
                catch ME
                    app.setStatus(app.lbl_AcqStatus,['Sim error: ' ME.message],'red');
                    app.log(['ERROR: ' ME.message]);
                end
            else
                app.setStatus(app.lbl_AcqStatus,'Acquiring...','blue'); drawnow;
                app.log('--- Hardware acquisition started ---');
                try
                    [dx,dy,rate] = acquire_data_psdc( ...
                        N, rate, app.fld_Vmax.Value, ...
                        app.fld_Gain.Value, app.fld_DevName.Value, ...
                        app.fld_ChX.Value, app.fld_ChY.Value, ...
                        app.dd_TermConfig.Value, @app.log);
                    app.data.raw_X = dx;
                    app.data.raw_Y = dy;
                    app.sampling_rate = rate;
                    app.State = "acquired";
                    app.setStatus(app.lbl_AcqStatus, ...
                        sprintf('Done — %d samples @ %.4g Hz', N+1, rate),'green');
                    app.log(sprintf('Acquisition done. %d samples, %.4g Hz.', N+1, rate));
                    beep();
                catch M
                    app.setStatus(app.lbl_AcqStatus,['Error: ' ME.message],'red');
                    app.log(['ERROR: ' ME.message]);
                end
            end
            app.updateButtons();
        end

        % ------------------------------------------------------------------
        function runDecimation(app)
            if app.State == "idle"
                app.setStatus(app.lbl_DecStatus,'Run acquisition first.','red'); return;
            end
            dec = round(app.fld_DecFactor.Value);
            app.setStatus(app.lbl_DecStatus,'Running...','blue'); drawnow;
            app.log(sprintf('--- Decimation (factor %d) ---',dec));
            try
                [s1,s2,s3,info] = filtproc_psdc(100.0, 0.48/dec, dec);
                app.txt_DecInfo.Value = info;

                min_N = (s3.taps+1)*s3.D*s2.D*s1.D + s2.taps*s2.D*s1.D + s1.taps*s1.D;
                N_raw = length(app.data.raw_X);
                app.log(sprintf('Minimum N for dec=%d: %d samples (acquired N=%d)', ...
                    dec, min_N, N_raw));
                if N_raw < min_N
                    app.setStatus(app.lbl_DecStatus, ...
                        sprintf('N too small — need at least %d for dec=%d', min_N, dec),'red');
                    app.log(sprintf('ERROR: N=%d is too small. Set N ≥ %d.', N_raw, min_N));
                    return;
                end

                % Decimate in memory — no intermediate files
                [dec_X, dec_Y] = kwfilt_psdc_mem(s1, s2, s3, ...
                    app.data.raw_X, app.data.raw_Y, @app.log);
                app.data.dec_X = dec_X;
                app.data.dec_Y = dec_Y;
                app.sampling_rate = app.sampling_rate / dec;
                app.State = "decimated";
                app.updateButtons();
                app.setStatus(app.lbl_DecStatus, ...
                    sprintf('Done — %d samples @ %.4g Hz eff.', length(dec_X), app.sampling_rate),'green');
                app.log(sprintf('Decimation done. %d samples, %.4g Hz.', ...
                    length(dec_X), app.sampling_rate));
            catch ME
                app.setStatus(app.lbl_DecStatus,['Error: ' ME.message],'red');
                app.log(['ERROR: ' ME.message]);
            end
        end

        % ------------------------------------------------------------------
        function runAnalysis(app)
            if app.State == "idle" || app.State == "acquired"
                app.setStatus(app.lbl_AnalStatus,'Run decimation first.','red'); return;
            end
            app.setStatus(app.lbl_AnalStatus,'Computing...','blue'); drawnow;
            app.log('--- Spectral analysis started ---');
            try
                X = app.data.dec_X;
                Y = app.data.dec_Y;
                if isempty(X), error('No decimated data — run decimation first.'); end
                app.log(sprintf('Data: %d points', length(X)));

                % Auto phase correction — angle(mean(X+iY)) is equivalent to
                % atan2(mean(Y),mean(X)) but handles the complex mean more cleanly
                if app.chk_PhaseCorr.Value
                    phi0 = angle(mean(X + 1i*Y));
                    Xc =  X*cos(phi0) + Y*sin(phi0);
                    Yc = -X*sin(phi0) + Y*cos(phi0);
                    app.log(sprintf('Phase correction: φ₀ = %.4f rad (%.2f°)', ...
                        phi0, rad2deg(phi0)));
                else
                    Xc=X; Yc=Y;
                end

                R   = sqrt(Xc.^2 + Yc.^2);
                Phi = atan2(Yc, Xc);

                [res, summary] = analyse_spectra_psdc( ...
                    Xc, Yc, R, Phi, length(Xc), ...
                    round(app.fld_Mmax.Value), ...
                    app.fld_Tcnst.Value, ...
                    app.fld_RollOrder.Value, ...
                    app.fld_FcorrMax.Value, ...
                    app.fld_Vbias.Value, ...
                    app.sampling_rate, ...
                    app.fld_Outfile.Value, ...
                    @app.log);

                app.results = res;
                app.txt_Results.Value = summary;
                app.State = "analysed";
                app.updateButtons();
                app.setStatus(app.lbl_AnalStatus, ...
                    sprintf('Done — written to %s', app.fld_Outfile.Value),'green');
                app.log(sprintf('Analysis complete. Output: %s', app.fld_Outfile.Value));
            catch ME
                app.setStatus(app.lbl_AnalStatus,['Error: ' ME.message],'red');
                app.log(['ERROR: ' ME.message]);
                app.log(ME.getReport('basic'));
            end
        end

        % ------------------------------------------------------------------
        function plotResults(app)
            if app.State ~= "analysed" || isempty(fieldnames(app.results))
                app.log('No results — run analysis first.'); return;
            end
            r  = app.results;
            f  = r.freq;
            xsc = 'linear'; if app.chk_LogX.Value, xsc='log'; end
            ysc = 'linear'; if app.chk_LogY.Value, ysc='log'; end

            cla(app.ax_Main); cla(app.ax_Sub);
            % Do not call legend('off') before replotting — in some MATLAB
            % versions this prevents the legend from reappearing. Instead,
            % let each plot branch call legend() directly with new labels,
            % which updates or creates it cleanly.

            ch = app.dd_PlotType.Value;

            switch ch

                case 'Sxx & Syy  —  PSD'
                    hold(app.ax_Main,'on');
                    plot(app.ax_Main,f,r.Sxx,'b-','LineWidth',1.3, ...
                        'DisplayName','S_{xx}  (in-phase)');
                    plot(app.ax_Main,f,r.Syy,'r-','LineWidth',1.3, ...
                        'DisplayName','S_{yy}  (quadrature)');
                    hold(app.ax_Main,'off');
                    legend(app.ax_Main,'Location','best');
                    ylabel(app.ax_Main,'PSD  (V²/Hz)');
                    title(app.ax_Main,'Power spectral density');
                    % Sub: f·Sxx
                    hold(app.ax_Sub,'on');
                    plot(app.ax_Sub,f,f.*r.Sxx,'b-','LineWidth',1.3, ...
                        'DisplayName','f·S_{xx}');
                    plot(app.ax_Sub,f,f.*r.Syy,'r-','LineWidth',1.0, ...
                        'DisplayName','f·S_{yy}');
                    hold(app.ax_Sub,'off');
                    legend(app.ax_Sub,'Location','best');
                    ylabel(app.ax_Sub,'f · PSD  (V²)');
                    title(app.ax_Sub,'f · S  vs  f  —  horizontal = pure 1/f');

                case 'Srr & Sφφ  —  amplitude & phase noise'
                    hold(app.ax_Main,'on');
                    plot(app.ax_Main,f,r.Srr,'k-','LineWidth',1.4, ...
                        'DisplayName','S_{RR}  (amplitude)');
                    plot(app.ax_Main,f,r.Spp,'m-','LineWidth',1.1, ...
                        'DisplayName','S_{\phi\phi}  (phase)');
                    hold(app.ax_Main,'off');
                    legend(app.ax_Main,'Location','best');
                    ylabel(app.ax_Main,'PSD  (V²/Hz  or  rad²/Hz)');
                    title(app.ax_Main,'Amplitude and phase noise spectra');
                    hold(app.ax_Sub,'on');
                    plot(app.ax_Sub,f,f.*r.Srr,'k-','LineWidth',1.3, ...
                        'DisplayName','f·S_{RR}');
                    plot(app.ax_Sub,f,f.*r.Spp,'m-','LineWidth',1.0, ...
                        'DisplayName','f·S_{\phi\phi}');
                    hold(app.ax_Sub,'off');
                    legend(app.ax_Sub,'Location','best');
                    ylabel(app.ax_Sub,'f · PSD');
                    title(app.ax_Sub,'f · S  vs  f');

                case 'f · Sxx  —  1/f deviation check'
                    plot(app.ax_Main,f,f.*r.Sxx,'b-','LineWidth',1.4);
                    ylabel(app.ax_Main,'f · S_{xx}  (V²)');
                    title(app.ax_Main,'f · S_{xx}  vs  f  —  flat line = pure 1/f');
                    hold(app.ax_Sub,'on');
                    plot(app.ax_Sub,f,r.Sxx,'b-','LineWidth',1.3,'DisplayName','S_{xx}');
                    if isfield(r,'Sxx_fit') && ~isempty(r.Sxx_fit)
                        plot(app.ax_Sub,f,r.Sxx_fit,'b--','LineWidth',1.0, ...
                            'DisplayName',sprintf('1/f fit  \\alpha=%.3f',r.alpha_xx));
                    end
                    hold(app.ax_Sub,'off');
                    legend(app.ax_Sub,'Location','best');
                    ylabel(app.ax_Sub,'S_{xx}  (V²/Hz)');
                    title(app.ax_Sub,sprintf('S_{xx} with 1/f fit  (\\alpha = %.3f)', r.alpha_xx));

                case 'f · Srr  —  1/f deviation (amplitude)'
                    plot(app.ax_Main,f,f.*r.Srr,'k-','LineWidth',1.4);
                    ylabel(app.ax_Main,'f · S_{RR}  (V²)');
                    title(app.ax_Main,'f · S_{RR}  vs  f  —  flat line = pure 1/f');
                    hold(app.ax_Sub,'on');
                    plot(app.ax_Sub,f,r.Srr,'k-','LineWidth',1.3,'DisplayName','S_{RR}');
                    if isfield(r,'Srr_fit') && ~isempty(r.Srr_fit)
                        plot(app.ax_Sub,f,r.Srr_fit,'k--','LineWidth',1.0, ...
                            'DisplayName',sprintf('1/f fit  \\alpha=%.3f',r.alpha_rr));
                    end
                    hold(app.ax_Sub,'off');
                    legend(app.ax_Sub,'Location','best');
                    ylabel(app.ax_Sub,'S_{RR}  (V²/Hz)');
                    title(app.ax_Sub,sprintf('S_{RR} with 1/f fit  (\\alpha = %.3f)', r.alpha_rr));

                case 'Cross-spectrum |Sxy| & coherence'
                    plot(app.ax_Main,f,abs(r.Sxy),'g-','LineWidth',1.4);
                    ylabel(app.ax_Main,'|S_{xy}|  (V²/Hz)');
                    title(app.ax_Main,'Cross-power spectral density |S_{xy}|');
                    % Coherence always on linear Y scale
                    plot(app.ax_Sub,f,r.coherence,'k-','LineWidth',1.2);
                    ylim(app.ax_Sub,[0 1.05]);
                    app.ax_Sub.YScale = 'linear';
                    ylabel(app.ax_Sub,'\gamma^2_{xy}');
                    title(app.ax_Sub, ...
                        'Coherence  \gamma^2 = |S_{xy}|^2 / (S_{xx} \cdot S_{yy})');
                    for ax=[app.ax_Main app.ax_Sub]
                        ax.XScale=xsc; xlabel(ax,'Frequency (Hz)');
                    end
                    app.ax_Main.YScale=ysc;
                    return;

                case '(1/V²) ∫Sxx df  —  integrated noise'
                    plot(app.ax_Main,f,r.int_Sxx_norm,'b-','LineWidth',1.4);
                    ylabel(app.ax_Main,'(1/V^2) \int S_{xx} df  (Hz^{-1})');
                    title(app.ax_Main,'Cumulative integrated noise — S_{xx} normalised by V^2');
                    plot(app.ax_Sub,f,r.int_Srr_norm,'k-','LineWidth',1.2);
                    ylabel(app.ax_Sub,'(1/V^2) \int S_{RR} df  (Hz^{-1})');
                    title(app.ax_Sub,'Cumulative integrated noise — S_{RR} normalised by V^2');
            end

            for ax=[app.ax_Main app.ax_Sub]
                ax.XScale=xsc; ax.YScale=ysc;
                xlabel(ax,'Frequency (Hz)');
                grid(ax,'on');
            end
            app.TabGroup.SelectedTab = app.Tab4_Plot;
            app.log(['Plot: ' ch]);
        end

        % ------------------------------------------------------------------
        function runSecondSpectrum(app)
            if app.State ~= "analysed"
                app.setStatus(app.lbl_S2Status,'Run analysis first (Tab 3).','red');
                return;
            end
            app.setStatus(app.lbl_S2Status,'Computing...','blue'); drawnow;
            app.log('--- Second spectrum ---');
            try
                X = app.data.dec_X;
                Y = app.data.dec_Y;
                if isempty(X), error('No decimated data in memory.'); end

                % Phase correction (same as analysis tab)
                if app.chk_PhaseCorr.Value
                    phi0 = angle(mean(X + 1i*Y));
                    Xc =  X*cos(phi0) + Y*sin(phi0);
                    Yc = -X*sin(phi0) + Y*cos(phi0);
                else
                    Xc=X; Yc=Y;
                end
                R=sqrt(Xc.^2+Yc.^2);

                switch app.dd_S2Channel.Value
                    case 'R  (amplitude)', sig=R;  chlabel='R';
                    case 'X  (in-phase)', sig=Xc; chlabel='X';
                    otherwise,            sig=Yc; chlabel='Y';
                end

                % Collect reference frequencies (skip zeros)
                frefs_raw = [app.fld_S2Fref1.Value, app.fld_S2Fref2.Value, ...
                             app.fld_S2Fref3.Value, app.fld_S2Fref4.Value];
                frefs = frefs_raw(frefs_raw > 0);
                if isempty(frefs)
                    error('Enter at least one positive reference frequency.');
                end
                % Validate all frefs are below the decimated Nyquist frequency
                nyquist = app.sampling_rate / 2;
                bad = frefs(frefs >= nyquist);
                if ~isempty(bad)
                    error('f_ref values [%s] Hz exceed Nyquist frequency %.4g Hz. Reduce f_ref or increase sampling rate.', ...
                        num2str(bad,'%.4g '), nyquist);
                end
                % Also warn if any fref is below the S2 frequency resolution
                Nsegs = round(app.fld_S2Nsegs.Value);
                L     = floor(length(sig) / Nsegs);
                df_seg = app.sampling_rate / L;
                too_low = frefs(frefs < df_seg);
                if ~isempty(too_low)
                    app.log(sprintf('WARNING: f_ref [%s] Hz below segment frequency resolution %.4g Hz — consider reducing K.', ...
                        num2str(too_low,'%.4g '), df_seg));
                end
                BW    = app.fld_S2BW.Value;
                fs    = app.sampling_rate;

                % Compute second spectrum for each f_ref
                colours = {'b','r','k','m'};
                cla(app.ax_S2Main);  hold(app.ax_S2Main,'on');
                cla(app.ax_S2Power); hold(app.ax_S2Power,'on');

                summary_lines = {'Second spectrum results:'; ''};

                for ki = 1:length(frefs)
                    fref = frefs(ki);
                    col  = colours{ki};

                    [f2, S2, Pk, alpha2, C2] = second_spectrum_psdc( ...
                        sig, fs, Nsegs, fref, BW, @app.log);

                    % Plot S2
                    plot(app.ax_S2Main, f2, S2, [col '-'], 'LineWidth', 1.3, ...
                        'DisplayName', sprintf('f_{ref}=%.4g Hz  (\\alpha=%.2f)', fref, alpha2));

                    % Plot fitted slope on S2
                    if ~isempty(f2)
                        S2fit = 10.^(polyval([-alpha2 C2], log10(f2)));
                        plot(app.ax_S2Main, f2, S2fit, [col '--'], 'LineWidth', 0.8, ...
                            'HandleVisibility','off');
                    end

                    % Plot Pk time series
                    plot(app.ax_S2Power, 1:length(Pk), Pk, [col '-'], 'LineWidth', 1.0, ...
                        'DisplayName', sprintf('f_{ref}=%.4g Hz', fref));

                    summary_lines{end+1} = sprintf( ...
                        'f_ref = %.4g Hz:  alpha2 = %.3f   S2(1Hz) = %.4e   N_segs = %d', ...
                        fref, alpha2, 10^C2, Nsegs);
                    summary_lines{end+1} = sprintf( ...
                        '  Pk mean = %.4e V²   Pk std = %.4e V²   CV = %.3f', ...
                        mean(Pk), std(Pk), std(Pk)/mean(Pk));

                    app.log(sprintf('f_ref=%.4g Hz: alpha2=%.3f', fref, alpha2));
                end

                hold(app.ax_S2Main,'off');
                hold(app.ax_S2Power,'off');
                legend(app.ax_S2Main,'Location','best','FontSize',9);
                legend(app.ax_S2Power,'Location','best','FontSize',9);
                app.ax_S2Main.XScale='log'; app.ax_S2Main.YScale='log';
                xlabel(app.ax_S2Main,'Frequency (Hz)');
                ylabel(app.ax_S2Main,'S^{(2)}(f)  (V^4/Hz)');
                title(app.ax_S2Main,sprintf('Second spectrum — %s channel', chlabel));
                grid(app.ax_S2Main,'on');
                grid(app.ax_S2Power,'on');

                % Interpretation
                summary_lines{end+1} = '';
                summary_lines{end+1} = 'Interpretation of alpha2:';
                summary_lines{end+1} = '  alpha2 ~ 0    : S(2) flat  -> Gaussian stationary 1/f noise (many independent fluctuators)';
                summary_lines{end+1} = '  alpha2 ~ 1    : S(2) ~ 1/f -> non-stationary or intermediate fluctuator regime';
                summary_lines{end+1} = '  alpha2 ~ 2    : S(2) ~ 1/f2 -> single dominant fluctuator (non-Gaussian)';
                summary_lines{end+1} = '  Compare with Gaussianity tab: excess kurtosis should correlate with non-flat S(2).';

                app.txt_S2Results.Value = summary_lines;
                app.setStatus(app.lbl_S2Status,'Done.','green');
                app.log('Second spectrum complete.');
                app.TabGroup.SelectedTab = app.Tab6_S2;
            catch ME
                app.setStatus(app.lbl_S2Status,['Error: ' ME.message],'red');
                app.log(['ERROR: ' ME.message]);
                app.log(ME.getReport('basic'));
            end
        end

        % ------------------------------------------------------------------
        function runGaussianity(app)
            if app.State ~= "analysed"
                app.setStatus(app.lbl_GaussStatus,'Run analysis first (Tab 3).','red');
                return;
            end
            app.setStatus(app.lbl_GaussStatus,'Computing...','blue'); drawnow;
            app.log('--- Gaussianity test ---');
            try
                X = app.data.dec_X;
                Y = app.data.dec_Y;
                if isempty(X), error('No decimated data in memory.'); end

                % Phase correction (same as analysis tab)
                if app.chk_PhaseCorr.Value
                    phi0 = angle(mean(X + 1i*Y));
                    Xc =  X*cos(phi0) + Y*sin(phi0);
                    Yc = -X*sin(phi0) + Y*cos(phi0);
                else
                    Xc=X; Yc=Y;
                end
                R=sqrt(Xc.^2+Yc.^2);

                % Select channel
                switch app.dd_GaussChannel.Value
                    case 'R  (amplitude)', sig=R;  chlabel='R';
                    case 'X  (in-phase)', sig=Xc; chlabel='X';
                    otherwise,            sig=Yc; chlabel='Y';
                end

                % Background removal via FFT
                bgpct = app.fld_BackgroundPct.Value;
                [residual, background] = remove_background_fft(sig, bgpct);

                nbins = round(app.fld_NBins.Value);
                [stats, gauss_x, gauss_y, edges, counts] = ...
                    gaussianity_stats(residual, nbins, app.sampling_rate, @app.log);

                % --- Time series plot ---
                t_vec = (0:length(sig)-1)' / app.sampling_rate;
                cla(app.ax_TimeSeries);
                hold(app.ax_TimeSeries,'on');
                plot(app.ax_TimeSeries, t_vec, sig,       'Color',[0.75 0.75 0.75], ...
                    'LineWidth',0.7,'DisplayName','Signal');
                plot(app.ax_TimeSeries, t_vec, background,'b-', ...
                    'LineWidth',1.2,'DisplayName','Background');
                plot(app.ax_TimeSeries, t_vec, residual,  'r-', ...
                    'LineWidth',0.8,'DisplayName','Residual (noise)');
                hold(app.ax_TimeSeries,'off');
                legend(app.ax_TimeSeries,'Location','best','FontSize',9);
                xlabel(app.ax_TimeSeries,'Time (s)');
                ylabel(app.ax_TimeSeries,sprintf('%s  (V)', chlabel));
                title(app.ax_TimeSeries, ...
                    sprintf('%s — background removed (lowest %.1f%% FFT bins zeroed)', ...
                    chlabel, bgpct));
                grid(app.ax_TimeSeries,'on');

                % --- Histogram + Gaussian fit ---
                cla(app.ax_Hist);
                hold(app.ax_Hist,'on');
                bar(app.ax_Hist, edges(1:end-1)+diff(edges)/2, counts, 1, ...
                    'FaceColor',[0.55 0.75 0.95],'EdgeColor','none', ...
                    'DisplayName','Data');
                plot(app.ax_Hist, gauss_x, gauss_y, 'r-', 'LineWidth',2, ...
                    'DisplayName','Gaussian fit');
                hold(app.ax_Hist,'off');
                legend(app.ax_Hist,'Location','best','FontSize',9);
                xlabel(app.ax_Hist,'Residual (V)');
                ylabel(app.ax_Hist,'Probability density');
                title(app.ax_Hist,'Histogram vs Gaussian');
                grid(app.ax_Hist,'on');

                % --- Normal Q-Q plot ---
                cla(app.ax_QQ);
                n      = length(residual);
                p      = ((1:n)' - 0.5) / n;
                theo_q = norminv_psdc(p);
                % Standardise: zero mean, unit variance before sorting
                samp_q = sort((residual - mean(residual)) / std(residual));
                hold(app.ax_QQ,'on');
                plot(app.ax_QQ, theo_q, samp_q, 'b.', 'MarkerSize',3, ...
                    'DisplayName','Data');
                ql = [theo_q(1) theo_q(end)];
                plot(app.ax_QQ, ql, ql, 'r-', 'LineWidth',1.5, ...
                    'DisplayName','Gaussian');
                hold(app.ax_QQ,'off');
                legend(app.ax_QQ,'Location','best','FontSize',9);
                xlabel(app.ax_QQ,'Theoretical quantiles (σ)');
                ylabel(app.ax_QQ,'Sample quantiles (σ)');
                title(app.ax_QQ,'Normal Q-Q plot');
                grid(app.ax_QQ,'on');

                app.txt_GaussResults.Value = stats;
                app.setStatus(app.lbl_GaussStatus,'Done.','green');
                app.log('Gaussianity test complete.');
                app.TabGroup.SelectedTab = app.Tab5_Gauss;
            catch ME
                app.setStatus(app.lbl_GaussStatus,['Error: ' ME.message],'red');
                app.log(['ERROR: ' ME.message]);
                app.log(ME.getReport('basic'));
            end
        end

        % ------------------------------------------------------------------
        function saveFigure(app)
            [fn,fp]=uiputfile({'*.png','PNG';'*.pdf','PDF';'*.fig','MATLAB figure'}, ...
                'Save figure','noise_plot.png');
            if isequal(fn,0), return; end
            exportgraphics(app.ax_Main,fullfile(fp,fn),'Resolution',300);
            app.log(['Figure saved: ' fullfile(fp,fn)]);
        end

        % ------------------------------------------------------------------
        function log(app, msg)
            t = datetime('now','Format','HH:mm:ss');
            newLine = {[char(t) '  ' msg]};
            logData = [app.txt_Log.Value; newLine];
            % Circular buffer — discard oldest lines beyond LOG_MAX_LINES
            if numel(logData) > app.LOG_MAX_LINES
                logData = logData(end-app.LOG_MAX_LINES+1:end);
            end
            app.txt_Log.Value = logData;
            scroll(app.txt_Log,'bottom'); drawnow limitrate;
        end

        function clearLog(app), app.txt_Log.Value={'Log cleared.'}; end

        function updateButtons(app)
            % Enable/disable pipeline buttons based on current state
            acq = ismember(app.State, ["acquired","decimated","analysed"]);
            dec = ismember(app.State, ["decimated","analysed"]);
            an  = app.State == "analysed";
            app.btn_Decimate.Enable = acq;
            app.btn_Analyse.Enable  = dec;
            app.btn_Plot.Enable     = an;
            app.btn_RunGauss.Enable = an;
            app.btn_RunS2.Enable    = an;
        end
        function setStatus(~,lbl,msg,col)
            lbl.Text=msg;
            switch col
                case 'green', lbl.FontColor=[0.0 0.55 0.0];
                case 'red',   lbl.FontColor=[0.8 0.0  0.0];
                case 'blue',  lbl.FontColor=[0.0 0.35 0.75];
                otherwise,    lbl.FontColor=[0.4 0.4  0.4];
            end
        end
    end

    % =====================================================================
    %  Startup / teardown
    % =====================================================================
    methods (Access = public)
        function app = PSDC_GUI()
            createComponents(app);
            registerApp(app, app.UIFigure);
            app.results = struct();
            app.updateButtons();
            if nargout==0, clear app; end
        end
        function delete(app), delete(app.UIFigure); end
    end
end


% =========================================================================
%  STANDALONE PIPELINE FUNCTIONS
% =========================================================================


% -------------------------------------------------------------------------
function [data_x, data_y] = simulate_data_psdc( ...
        N, fs, alpha, noise_amp, f_carrier, phase_deg, gain, logfn)
% Generate synthetic lock-in data with 1/f noise for pipeline testing.
%
% Signal model (lock-in output at baseband after demodulation):
%   R(t)  = V_signal * [1 + n(t)]        amplitude fluctuation
%   X(t)  = R(t) * cos(φ₀) / gain        in-phase channel
%   Y(t)  = R(t) * sin(φ₀) / gain        quadrature channel
%
% n(t) is 1/f noise with S_n ∝ f^{-alpha}.
% White ADC noise is added at -80 dB relative to signal level.

    logfn(sprintf('[SIM] α=%.2f  noise=%.3g V  f_carrier=%.4g Hz  φ₀=%.1f°  gain=%.4g', ...
        alpha, noise_amp, f_carrier, phase_deg, gain));

    Npts = N + 1;
    phi0 = deg2rad(phase_deg);

    % --- 1/f noise via spectral shaping in the frequency domain ---
    rng('shuffle');
    white  = randn(Npts,1) + 1i*randn(Npts,1);
    freqs  = (0:Npts-1)' * (fs/Npts);
    % Add a low-frequency cutoff at 1/T (one full record length) to prevent
    % the f^{-alpha/2} shaping from diverging as f→0. This is physically
    % motivated: most 1/f processes have a low-frequency rolloff.
    freqs  = max(freqs, fs/Npts);

    shape    = freqs .^ (-alpha/2);
    shape(1) = 0;                       % force zero mean (no DC drift)

    colored = real(ifft(fft(white) .* shape));
    colored = colored / std(colored) * noise_amp;   % normalise to requested RMS

    % --- Amplitude signal R(t) = V_signal * (1 + n(t)) ---
    V_signal = 1.0;                     % 1 V carrier amplitude at lock-in output
    R = V_signal * (1 + colored);

    % --- White ADC noise floor at -80 dB ---
    adc_rms = V_signal * 10^(-80/20);
    adc_x   = adc_rms * randn(Npts,1);
    adc_y   = adc_rms * randn(Npts,1);

    % --- Project onto X and Y via lock-in phase ---
    data_x = (R * cos(phi0) + adc_x) / gain;
    data_y = (R * sin(phi0) + adc_y) / gain;

    logfn(sprintf('[SIM] Output RMS — X: %.4g V   Y: %.4g V   (after gain)', ...
        rms(data_x), rms(data_y)));
    logfn(sprintf('[SIM] 1/f noise RMS: %.4g V   ADC floor: %.4g V', ...
        noise_amp/gain, adc_rms/gain));
end


% -------------------------------------------------------------------------
function [data_x, data_y, actual_rate] = acquire_data_psdc( ...
        N, D, vmaxx, gain, dev, chx, chy, term, logfn)

    if vmaxx<=1.25,    vrngx=1.25;
    elseif vmaxx<=2.5, vrngx=2.5;
    elseif vmaxx<=5.0, vrngx=5.0;
    else,              vrngx=10.0;
    end
    x1=2*vrngx/(65536*gain); %#ok<NASGU>
    x2=vrngx/gain;           %#ok<NASGU>

    supported=[0.1 0.2 0.5 1 2 5 10];
    hw=supported(find(supported>=vrngx,1,'first'));
    if isempty(hw), hw=10; end
    logfn(sprintf('Hardware range: ±%.1f V', hw));

    if D>125e3
        logfn(sprintf('WARNING: rate clamped to 125 kHz (requested %.0f Hz)',D));
        D=125e3;
    end

    logfn(sprintf('Configuring %s  %s(X)  %s(Y)  %s', dev, chx, chy, term));
    dq=daq('ni'); dq.Rate=D;
    cx=addinput(dq,dev,chx,'Voltage'); cx.Range=[-hw hw]; cx.TerminalConfig=term;
    cy=addinput(dq,dev,chy,'Voltage'); cy.Range=[-hw hw]; cy.TerminalConfig=term;

    logfn(sprintf('Acquiring %d samples...', N+1));
    raw=read(dq,N+1,'OutputFormat','Matrix');
    data_x=raw(:,1)/gain; data_y=raw(:,2)/gain;
    actual_rate=D;
end


% -------------------------------------------------------------------------
function [s1,s2,s3,info] = filtproc_psdc(A, Fp, dec_factor)

    PI=pi;
    if A<=21,     kwD=0.9222;                       alpha=0;
    elseif A<=50, kwD=(A-7.95)/(2*2.285*PI);        alpha=0.5842*(A-21)^0.4+0.07886*(A-21);
    else,         kwD=(A-7.95)/(2*2.285*PI);        alpha=0.1102*(A-8.7);
    end

    D1=floor(sqrt(double(dec_factor)));
    while mod(dec_factor,D1)~=0, D1=D1+1; end
    D2=floor(sqrt(double(dec_factor)/double(D1)));
    while mod(dec_factor/D1,D2)~=0, D2=D2+1; end
    D3=dec_factor/(D1*D2);
    if D2<D3, tmp=D3; D3=D2; D2=tmp; end

    fs1=1/D1-Fp; fs2=1/(D1*D2)-Fp; fs3=1/(D1*D2*D3)-Fp;
    F1=1; F2=F1/D1; F3=F2/D2;

    t1=floor(kwD*F1/(fs1-Fp))+1; if mod(t1,2)==0, t1=t1+1; end
    t2=floor(kwD*F2/(fs2-Fp))+1; if mod(t2,2)==0, t2=t2+1; end
    t3=floor(kwD*F3/(fs3-Fp))+1; if mod(t3,2)==0, t3=t3+1; end

    hn1=kaiser_fir_psdc(t1,Fp,fs1,F1,alpha);
    hn2=kaiser_fir_psdc(t2,Fp,fs2,F2,alpha);
    hn3=kaiser_fir_psdc(t3,Fp,fs3,F3,alpha);

    s1=struct('D',D1,'taps',t1,'hn',hn1,'fs',fs1,'F',F1);
    s2=struct('D',D2,'taps',t2,'hn',hn2,'fs',fs2,'F',F2);
    s3=struct('D',D3,'taps',t3,'hn',hn3,'fs',fs3,'F',F3);

    info={ ...
        sprintf('Kaiser  alpha=%.4f   kwD=%.4f   attn=%.0f dB',alpha,kwD,A);
        sprintf('Passband edge  Fp=%.6f  (normalised)',Fp);
        '';
        sprintf('Stage 1:  D=%-3d  taps=%-5d  fs=%.6f  F=%.4f',D1,t1,fs1,F1);
        sprintf('Stage 2:  D=%-3d  taps=%-5d  fs=%.6f  F=%.4f',D2,t2,fs2,F2);
        sprintf('Stage 3:  D=%-3d  taps=%-5d  fs=%.6f  F=%.4f',D3,t3,fs3,F3);
        '';
        sprintf('Total decimation: %d × %d × %d = %d',D1,D2,D3,D1*D2*D3)};
end

function hn=kaiser_fir_psdc(taps,Fp,fs,F,alpha)
    Fc=0.5*(Fp+fs); M=(taps-1)/2; hn=zeros(1,M+1);
    I0a=bessel_I0_psdc(alpha);
    for i=0:M
        beta=alpha*sqrt(max(0,1-(2*i/taps-1)^2));
        ak=bessel_I0_psdc(beta)/I0a;
        arg=double(i)-0.5*double(taps);
        if abs(arg)<1e-10, hn(i+1)=2*Fc/F*ak;
        else, hn(i+1)=sin(2*pi*Fc*arg/F)/(pi*arg)*ak; end
    end
end

function r=bessel_I0_psdc(x)
    r=1;
    for i=1:29
        p=1; for j=1:i, p=p*(x/(2*j)); end
        r=r+p^2;
    end
end


% -------------------------------------------------------------------------
function [out_X, out_Y] = kwfilt_psdc_mem(s1, s2, s3, raw_X, raw_Y, logfn)
% 3-stage FIR decimation operating entirely in memory (no intermediate files).
% Returns the decimated X and Y vectors directly.

    N0 = length(raw_X);
    N1 = floor((N0 - s1.taps) / s1.D);
    N2 = floor((N1 - s2.taps) / s2.D);
    N3 = floor((N2 - s3.taps) / s3.D);

    if N1 < s2.taps + 1
        error(['Too few samples after stage 1 (%d) for stage 2 filter (%d taps). ' ...
               'Increase N to at least %d.'], N1, s2.taps, (s2.taps+1)*s1.D + s1.taps);
    end
    if N2 < s3.taps + 1
        error(['Too few samples after stage 2 (%d) for stage 3 filter (%d taps). ' ...
               'Increase N.'], N2, s3.taps);
    end
    if N3 < 1
        error('No samples remain after stage 3. Increase N or reduce decimation factor.');
    end

    logfn(sprintf('Samples: raw=%d → s1=%d → s2=%d → s3=%d', N0, N1, N2, N3));

    logfn('Decimating X...');
    tmp1 = apply_dec_stage_mem(s1, raw_X);
    tmp2 = apply_dec_stage_mem(s2, tmp1);
    out_X = apply_dec_stage_mem(s3, tmp2);

    logfn('Decimating Y...');
    tmp1 = apply_dec_stage_mem(s1, raw_Y);
    tmp2 = apply_dec_stage_mem(s2, tmp1);
    out_Y = apply_dec_stage_mem(s3, tmp2);
end


function out = apply_dec_stage_mem(stage, raw)
% Single FIR decimation stage operating on an in-memory vector.
% Filter transients (first M output samples) are discarded — see comments
% in the file-based apply_dec_stage for the rationale.

    taps = stage.taps;
    D    = stage.D;
    hn   = stage.hn;
    M    = (taps - 1) / 2;
    N    = length(raw);

    if N < taps + 1
        error('Stage input too short: %d samples, need ≥ %d (filter taps: %d).', ...
            N, taps+1, taps);
    end

    warmup_in = taps - 1;   % input samples needed to flush group delay

    % Pre-allocate output (conservative upper bound)
    max_out = floor((N - taps) / D) + 1;
    out     = zeros(max_out, 1);
    n_out   = 0;

    buf     = zeros(taps + 1, 1);
    buf(1:taps) = raw(1:taps);
    count   = 0;
    flushed = 0;

    for n = taps+1 : N
        count = count + 1;
        buf(taps+1) = raw(n);
        s = 0;
        for j = 0:M
            s = s + hn(j+1) * (buf(j+1) + buf(taps-j+1));
        end
        if count == D
            if flushed >= warmup_in
                n_out = n_out + 1;
                out(n_out) = s;
            else
                flushed = flushed + D;
            end
            count = 0;
        end
        buf(1:taps) = buf(2:taps+1);
    end

    out = out(1:n_out);   % trim to actual output length
end

function apply_dec_stage(stage, infile, outfile)
    taps=stage.taps; D=stage.D; hn=stage.hn; M=(taps-1)/2;
    fid=fopen(infile,'r'); raw=fscanf(fid,'%f'); fclose(fid);
    N_file=length(raw);

    % Guard: need at least taps+1 samples to produce any output
    if N_file < taps + 1
        error('Stage input too short: %d samples available, need at least %d (filter has %d taps).', ...
            N_file, taps+1, taps);
    end

    % The FIR filter has group delay of M = (taps-1)/2 samples.
    % The first M output samples are contaminated by the filter warm-up
    % (the buffer was primed with zeros, not real data). We run the filter
    % for M extra input samples before writing anything to output, which
    % flushes the warm-up transient. This costs M/D output samples but
    % ensures the spectrum is not biased at low frequencies.
    warmup_in = taps - 1;   % input samples needed to flush group delay

    buf=zeros(taps+1,1);
    buf(1:taps)=raw(1:taps);   % prime the sliding window

    fid=fopen(outfile,'w');
    count=0;
    flushed=0;   % counts input samples processed during warm-up

    for n=taps+1:N_file
        count=count+1; buf(taps+1)=raw(n);
        s=0; for j=0:M, s=s+hn(j+1)*(buf(j+1)+buf(taps-j+1)); end
        if count==D
            if flushed >= warmup_in
                fprintf(fid,'%e\n',s);
            else
                flushed = flushed + D;  % count discarded input samples
            end
            count=0;
        end
        buf(1:taps)=buf(2:taps+1);
    end
    fclose(fid);
end


% -------------------------------------------------------------------------
function [res, summary] = analyse_spectra_psdc( ...
        X, Y, R, Phi, npts, mmax, tcnst, roll, fcorrmax, Vbias, fs, outfile, logfn)
% Compute all spectra and diagnostics.

    PI=pi;
    mmin=8;
    while floor(0.5*(npts/mmin-1))>16384, mmin=mmin*2; end
    logfn(sprintf('mmin=%d  mmax=%d  roll=%.0f  tau=%.4g s  fcorrmax=%.4g Hz', ...
        mmin,mmax,roll,tcnst,fcorrmax));

    freq_all=zeros(0,1); Sxx_all=zeros(0,1); Syy_all=zeros(0,1);
    Srr_all=zeros(0,1);  Spp_all=zeros(0,1); Sxy_all=zeros(0,1,'like',1i);

    m=mmax; first=true;
    while m>=mmin
        k=floor(0.5*(npts/m-1));
        df=fs/(2*m);

        [px,py,pxy] = spctrm_cross_psdc(X,Y,m,k);
        [pr,pp,~  ] = spctrm_cross_psdc(R,Phi,m,k);

        for i=1:m
            fi=(i-1)*df;
            if fcorrmax>0 && fi>fcorrmax
                corr=1;
            else
                corr=(1+(2*PI*fi*tcnst)^2)^roll;
            end
            px(i)=px(i)*corr/fs; py(i)=py(i)*corr/fs;
            pr(i)=pr(i)*corr/fs; pp(i)=pp(i)*corr/fs;
            pxy(i)=pxy(i)*corr/fs;
        end

        if first, ibins=2:5; else, ibins=4:5; end
        if m==mmin, ibins=union(ibins,6:m); end

        for i=ibins(:)'
            fi=(i-1)*df;
            freq_all(end+1,1)=fi; %#ok<AGROW>
            Sxx_all(end+1,1)=px(i); %#ok<AGROW>
            Syy_all(end+1,1)=py(i); %#ok<AGROW>
            Srr_all(end+1,1)=pr(i); %#ok<AGROW>
            Spp_all(end+1,1)=pp(i); %#ok<AGROW>
            Sxy_all(end+1,1)=pxy(i);%#ok<AGROW>
        end
        first=false; m=floor(m/2);
    end

    % Sort by frequency
    [freq_all,idx]=sort(freq_all);
    Sxx_all=Sxx_all(idx); Syy_all=Syy_all(idx);
    Srr_all=Srr_all(idx); Spp_all=Spp_all(idx);
    Sxy_all=Sxy_all(idx);

    % Coherence (clamped to [0,1])
    coh=min(abs(Sxy_all).^2./(Sxx_all.*Syy_all), 1);

    % Cumulative integrated noise, normalised by V²
    df_v=diff(freq_all);
    int_Sxx=cumsum([0; (Sxx_all(1:end-1)+Sxx_all(2:end))/2.*df_v])/Vbias^2;
    int_Srr=cumsum([0; (Srr_all(1:end-1)+Srr_all(2:end))/2.*df_v])/Vbias^2;

    % 1/f slope fits
    valid=freq_all>0 & Sxx_all>0 & isfinite(Sxx_all);
    [alpha_xx, C_xx, Sxx_fit] = fit_1f_slope(freq_all,Sxx_all,valid,logfn,'Sxx');
    valid=freq_all>0 & Srr_all>0 & isfinite(Srr_all);
    [alpha_rr, C_rr, Srr_fit] = fit_1f_slope(freq_all,Srr_all,valid,logfn,'Srr');

    % Hooge-like parameter: Sv(1Hz)/V²
    Hooge_xx = 10^C_xx / Vbias^2;
    Hooge_rr = 10^C_rr / Vbias^2;

    % Pack results struct
    res.freq         = freq_all;
    res.Sxx          = Sxx_all;
    res.Syy          = Syy_all;
    res.Srr          = Srr_all;
    res.Spp          = Spp_all;
    res.Sxy          = Sxy_all;
    res.coherence    = coh;
    res.int_Sxx_norm = int_Sxx;
    res.int_Srr_norm = int_Srr;
    res.alpha_xx     = alpha_xx;
    res.alpha_rr     = alpha_rr;
    res.Sxx_fit      = Sxx_fit;
    res.Srr_fit      = Srr_fit;
    res.Hooge_xx     = Hooge_xx;
    res.Hooge_rr     = Hooge_rr;

    % Write output file
    fpp=fopen(outfile,'w');
    fprintf(fpp,'# PSDC 1/f noise analysis output\n');
    fprintf(fpp,'# Vbias=%.6g V   fs=%.6g Hz   roll=%.0f   tau=%.6g s\n',Vbias,fs,roll,tcnst);
    fprintf(fpp,'# alpha_xx=%.5f  alpha_rr=%.5f\n',alpha_xx,alpha_rr);
    fprintf(fpp,'# Sv(1Hz)/V2_xx=%.5e   Sv(1Hz)/V2_rr=%.5e\n',Hooge_xx,Hooge_rr);
    fprintf(fpp,'# int_Sxx/V2=%.5e   int_Srr/V2=%.5e  (full band)\n', ...
        int_Sxx(end),int_Srr(end));
    fprintf(fpp,'%-13s\t%-13s\t%-13s\t%-13s\t%-13s\t%-13s\t%-13s\t%s\n', ...
        'freq','Sxx','Syy','Srr','Spp','Re_Sxy','Im_Sxy','coherence');
    for i=1:length(freq_all)
        fprintf(fpp,'%e\t%e\t%e\t%e\t%e\t%e\t%e\t%e\n', ...
            freq_all(i),Sxx_all(i),Syy_all(i),Srr_all(i),Spp_all(i), ...
            real(Sxy_all(i)),imag(Sxy_all(i)),coh(i));
    end
    fclose(fpp);

    % Summary cell array for GUI text area
    summary={ ...
        sprintf('Frequency range:  %.4g – %.4g Hz   (%d bins)', ...
            freq_all(1),freq_all(end),length(freq_all));
        '';
        '--- 1/f slope  S(f) = A · f^{-alpha}  (log-log linear fit) ---';
        sprintf('  Sxx:  alpha = %.4f     S(1 Hz) = %.4e V²/Hz', alpha_xx, 10^C_xx);
        sprintf('  Srr:  alpha = %.4f     S(1 Hz) = %.4e V²/Hz', alpha_rr, 10^C_rr);
        '';
        '--- Normalised integrated noise  (1/V²) × ∫S df ---';
        sprintf('  ∫Sxx df / V² = %.4e   (full band)', int_Sxx(end));
        sprintf('  ∫Srr df / V² = %.4e   (full band)', int_Srr(end));
        '';
        '--- Hooge-like parameter  Sv(1 Hz) / V²  ---';
        sprintf('  From Sxx: %.4e  V⁻²·Hz⁻¹', Hooge_xx);
        sprintf('  From Srr: %.4e  V⁻²·Hz⁻¹', Hooge_rr);
        '  (Multiply by number of carriers N to get Hooge parameter γ)';
        '';
        sprintf('Vbias = %.4g V    fs_eff = %.4g Hz', Vbias, fs)};
end


% -------------------------------------------------------------------------
function [alpha, C, S_fit] = fit_1f_slope(freq, S, valid, logfn, label)
% Log-log linear fit:  log10(S) = -alpha*log10(f) + C

    lf=log10(freq(valid)); lS=log10(S(valid));
    p=polyfit(lf,lS,1);
    alpha=-p(1); C=p(2);
    S_fit=10.^polyval(p,log10(max(freq,eps)));
    S_fit(~valid)=NaN;
    logfn(sprintf('1/f fit %s:  alpha=%.4f   S(1Hz)=%.4e', label, alpha, 10^C));
end


% -------------------------------------------------------------------------
function [px, py, pxy] = spctrm_cross_psdc(X, Y, m, k)
% Welch cross-periodogram for two channels simultaneously.
% Window: Hanning (matches original PSDC.C definition).
% Returns raw (unnormalised by fs) PSD arrays of length m.
% pxy is complex: pxy(j) = <Zx(j) · conj(Zy(j))>

    mm=2*m; m4=2*mm;
    facm=m-0.5; facp=1/(m+0.5);
    j_v=(1:mm)';
    win=0.5*(1-cos(pi*(j_v-1)*facm*facp^2));
    sumw=sum(win.^2);

    px=zeros(m,1); py=zeros(m,1); pxy=zeros(m,1,'like',1i);
    den=0; pX=1; pY=1;

    if pX+m-1>length(X), return; end
    w2x=X(pX:pX+m-1); pX=pX+m;
    w2y=Y(pY:pY+m-1); pY=pY+m;

    for kk=1:k
        xX=zeros(3*m,1); xY=zeros(3*m,1);
        xX(1:m)=w2x; xY(1:m)=w2y;
        if pX+m-1>length(X), break; end
        w2x=X(pX:pX+m-1); pX=pX+m;
        w2y=Y(pY:pY+m-1); pY=pY+m;
        xX(m+1:mm)=w2x; xY(m+1:mm)=w2y;
        if pX+m-1>length(X), break; end
        w2x=X(pX:pX+m-1); pX=pX+m;
        w2y=Y(pY:pY+m-1); pY=pY+m;
        xX(mm+1:3*m)=w2x; xY(mm+1:3*m)=w2y;

        xX=detrend_psdc(xX); xY=detrend_psdc(xY);

        zX=(xX(1:mm)+1i*xX(m+1:m+mm)).*win;
        zY=(xY(1:mm)+1i*xY(m+1:m+mm)).*win;
        ZX=fft(zX,mm); ZY=fft(zY,mm);

        px(1)=px(1)+abs(ZX(1))^2;
        py(1)=py(1)+abs(ZY(1))^2;
        pxy(1)=pxy(1)+ZX(1)*conj(ZY(1));
        for j=2:m
            px(j) =px(j) +abs(ZX(j))^2+abs(ZX(mm+2-j))^2;
            py(j) =py(j) +abs(ZY(j))^2+abs(ZY(mm+2-j))^2;
            pxy(j)=pxy(j)+ZX(j)*conj(ZY(j))+ZX(mm+2-j)*conj(ZY(mm+2-j));
        end
        den=den+sumw;
    end
    den=den*m4;
    if den>0, px=px*m/den; py=py*m/den; pxy=pxy*m/den; end
end


function x=detrend_psdc(x)
    n=length(x); idx=(1:n)'/n;
    sx=sum(idx); sy=sum(x); sxy=sum(x.*idx); sxx=sum(idx.^2);
    b=(n*sxy-sx*sy)/(n*sxx-sx^2);
    a=sy/n-b*sx/n;
    x=x-(a+b*idx);
end


% -------------------------------------------------------------------------
function [residual, background] = remove_background_fft(sig, bgpct)
% Remove the slowly-varying carrier background from a time series via FFT.
%
% Method:
%   1. FFT the signal.
%   2. Zero the lowest bgpct% of bins ranked by amplitude — these carry
%      the DC and low-frequency background (carrier, drift).
%   3. IFFT the zeroed spectrum -> residual noise.
%   4. background = sig - residual.
%
% bgpct = 0 skips removal (residual = sig - mean(sig)).
% bgpct = 1 (default) removes the lowest 1% of bins by amplitude.

    N   = length(sig);
    S   = fft(sig);
    amp = abs(S);

    if bgpct > 0
        % Number of bins to zero (symmetric: zero both positive and negative freq)
        n_zero = max(1, round(bgpct/100 * N/2));

        % Find bins with largest amplitude — these are background
        [~, sorted_idx] = sort(amp, 'descend');
        zero_idx = sorted_idx(1 : n_zero);
        S_filt = S;
        S_filt(zero_idx) = 0;
        % Zero the conjugate mirror bins too (maintain real output)
        mirror = mod(N - zero_idx + 2, N) + 1;
        S_filt(mirror) = 0;

        residual   = real(ifft(S_filt));
    else
        residual = sig - mean(sig);
    end

    background = sig - residual;
end


% -------------------------------------------------------------------------
function [stats, gauss_x, gauss_y, edges, counts_norm] = ...
        gaussianity_stats(residual, nbins, fs, logfn)
% Compute Gaussianity statistics on a noise residual vector.
%
% Returns:
%   stats        — cell array of result strings for the GUI text area
%   gauss_x/y    — x and y for the fitted Gaussian PDF curve
%   edges        — histogram bin edges
%   counts_norm  — normalised histogram counts (probability density)

    n    = length(residual);
    mu   = mean(residual);
    sig  = std(residual);
    var_ = sig^2;

    % Higher moments (standardised)
    skew = mean(((residual - mu)/sig).^3);          % skewness
    kurt = mean(((residual - mu)/sig).^4) - 3;      % excess kurtosis (0 for Gaussian)

    % Standard errors for skewness and kurtosis under H0: Gaussian
    se_skew = sqrt(6/n);
    se_kurt = sqrt(24/n);

    % z-scores for normality test
    z_skew = skew / se_skew;
    z_kurt = kurt / se_kurt;

    % Jarque-Bera statistic: JB = n/6*(S^2 + K^2/4), chi-squared(2) under H0
    JB   = n/6 * (skew^2 + kurt^2/4);
    % p-value from chi-squared CDF with 2 dof (approximate)
    p_JB = 1 - chi2cdf_approx(JB, 2);

    % Shapiro-Wilk approximation via normal scores correlation
    sorted_r   = sort(residual);
    expected_q = norminv_psdc(((1:n)'-0.5)/n) * sig + mu;
    sw_corr    = corr_psdc(sorted_r, expected_q);

    % Histogram (normalised to probability density)
    [counts_raw, edges] = histcounts(residual, nbins);
    bin_width    = edges(2) - edges(1);
    counts_norm  = counts_raw / (sum(counts_raw) * bin_width);

    % Gaussian PDF curve for overlay
    gauss_x = linspace(edges(1), edges(end), 500)';
    gauss_y = normpdf_psdc(gauss_x, mu, sig);

    % Interpretation strings
    skew_interp = interpret_skew(skew, z_skew);
    kurt_interp = interpret_kurt(kurt, z_kurt);
    gauss_flag  = 'GAUSSIAN';
    if abs(z_skew)>2 || abs(z_kurt)>2 || p_JB<0.05
        gauss_flag = 'NON-GAUSSIAN';
    end

    logfn(sprintf('Gaussianity: skew=%.4f (z=%.2f)  kurt=%.4f (z=%.2f)  JB=%.2f (p=%.4f)', ...
        skew, z_skew, kurt, z_kurt, JB, p_JB));

    stats = { ...
        sprintf('N = %d samples    fs_eff = %.4g Hz', n, fs);
        '';
        '--- Moments of noise residual ---';
        sprintf('  Mean         μ  =  %+.4e  V   (should be ≈ 0)', mu);
        sprintf('  Std dev      σ  =  %.4e   V');
        sprintf('  Variance     σ² =  %.4e   V²', var_);
        '';
        '--- Shape statistics (Gaussian = 0) ---';
        sprintf('  Skewness        =  %+.4f   (z = %+.2f,  SE = %.3f)  — %s', ...
            skew, z_skew, se_skew, skew_interp);
        sprintf('  Excess kurtosis =  %+.4f   (z = %+.2f,  SE = %.3f)  — %s', ...
            kurt, z_kurt, se_kurt, kurt_interp);
        '';
        '--- Normality tests ---';
        sprintf('  Jarque-Bera statistic  JB = %.4f   p = %.4f   → %s', ...
            JB, p_JB, ternary(p_JB>0.05,'Cannot reject Gaussian (p>0.05)', ...
            'Reject Gaussian (p≤0.05)'));
        sprintf('  Normal-score correlation  r = %.6f   → %s', ...
            sw_corr, ternary(sw_corr>0.999,'Excellent Gaussian fit', ...
            ternary(sw_corr>0.995,'Good Gaussian fit','Deviations from Gaussian detected')));
        '';
        sprintf('  Overall assessment:  >> %s <<', gauss_flag);
        '';
        '--- Physical interpretation ---';
        ternary(abs(kurt)<0.5, ...
            '  Kurtosis normal: consistent with thermal / Johnson noise.', ...
            ternary(kurt>0.5, ...
            '  Excess kurtosis > 0: heavy tails — may indicate switching noise,', ...
            '  Negative kurtosis: lighter tails than Gaussian — rare, check data.'));
        ternary(kurt>0.5, ...
            '  two-level fluctuators, or non-stationary process.','');
        ternary(abs(skew)>0.3, ...
            sprintf('  Skewness = %.3f: asymmetric distribution — check for clipping', skew), ...
            '  Skewness near zero: symmetric noise, as expected.');
        ternary(abs(skew)>0.3,'  or a rectified noise source.','')
    };

    % Remove blank lines at the end of the physical interpretation
    while ~isempty(stats) && isempty(strtrim(stats{end}))
        stats(end) = [];
    end

    % Add sigma line to stats now that sig is available
    stats{5} = sprintf('  Std dev      σ  =  %.4e   V', sig);
end


function s = ternary(cond, a, b)
    if cond, s=a; else, s=b; end
end

function s = interpret_skew(skew, z)
    if abs(z) < 2,    s='not significant';
    elseif skew > 0,  s='significant positive skew';
    else,             s='significant negative skew';
    end
end

function s = interpret_kurt(kurt, z)
    if abs(z) < 2,   s='not significant (Gaussian-like)';
    elseif kurt > 0, s='leptokurtic — heavy tails (switching noise?)';
    else,            s='platykurtic — light tails';
    end
end

function p = chi2cdf_approx(x, k)
% Chi-squared CDF. For k=2 (Jarque-Bera test) the exact closed form is used:
%   CDF(x; 2) = 1 - exp(-x/2)
% For other k, the Wilson-Hilferty normal approximation is used.
    if k == 2
        p = 1 - exp(-x/2);   % exact for chi-squared with 2 dof
    else
        mu_z = 1 - 2/(9*k);
        si_z = sqrt(2/(9*k));
        z    = ((x/k)^(1/3) - mu_z) / si_z;
        p    = 0.5*(1 + erf(z/sqrt(2)));
    end
    p = min(max(p, 0), 1);
end


% -------------------------------------------------------------------------
%  Toolbox-free statistical functions (no Statistics Toolbox required)
% -------------------------------------------------------------------------

function y = normpdf_psdc(x, mu, sigma)
% Normal probability density function.
    y = exp(-0.5*((x-mu)/sigma).^2) / (sigma*sqrt(2*pi));
end


function q = norminv_psdc(p)
% Inverse normal CDF (quantile function) for standard normal.
% Uses the rational approximation of Beasley & Springer (1977),
% refined by Moshier — accurate to ~1e-9 over (0,1).
    q = zeros(size(p));
    for i = 1:numel(p)
        q(i) = rational_norminv(p(i));
    end
end

function x = rational_norminv(p)
% Scalar inverse normal CDF via rational approximation.
    if p <= 0,    x = -Inf; return; end
    if p >= 1,    x =  Inf; return; end
    if p == 0.5,  x =  0;   return; end

    % Coefficients (Abramowitz & Stegun 26.2.23 + Peter Acklam refinement)
    a = [-3.969683028665376e+01,  2.209460984245205e+02, ...
         -2.759285104469687e+02,  1.383577518672690e+02, ...
         -3.066479806614716e+01,  2.506628277459239e+00];
    b = [-5.447609879822406e+01,  1.615858368580409e+02, ...
         -1.556989798598866e+02,  6.680131188771972e+01, ...
         -1.328068155288572e+01];
    c = [-7.784894002430293e-03, -3.223964580411365e-01, ...
         -2.400758277161838e+00, -2.549732539343734e+00, ...
          4.374664141464968e+00,  2.938163982698783e+00];
    d = [ 7.784695709041462e-03,  3.224671290700398e-01, ...
          2.445134137142996e+00,  3.754408661907416e+00];

    p_low  = 0.02425;
    p_high = 1 - p_low;

    if p < p_low
        q_ = sqrt(-2*log(p));
        x  = (((((c(1)*q_+c(2))*q_+c(3))*q_+c(4))*q_+c(5))*q_+c(6)) / ...
              ((((d(1)*q_+d(2))*q_+d(3))*q_+d(4))*q_+1);
    elseif p <= p_high
        q_ = p - 0.5;
        r  = q_^2;
        x  = (((((a(1)*r+a(2))*r+a(3))*r+a(4))*r+a(5))*r+a(6))*q_ / ...
              (((((b(1)*r+b(2))*r+b(3))*r+b(4))*r+b(5))*r+1);
    else
        q_ = sqrt(-2*log(1-p));
        x  = -(((((c(1)*q_+c(2))*q_+c(3))*q_+c(4))*q_+c(5))*q_+c(6)) / ...
               ((((d(1)*q_+d(2))*q_+d(3))*q_+d(4))*q_+1);
    end
end


function r = corr_psdc(x, y)
% Pearson correlation coefficient between two vectors (no toolbox needed).
    x = x(:) - mean(x);
    y = y(:) - mean(y);
    r = sum(x.*y) / sqrt(sum(x.^2) * sum(y.^2));
end


% -------------------------------------------------------------------------
function [f2, S2, Pk, alpha2, C2] = second_spectrum_psdc( ...
        sig, fs, Nsegs, fref, BW, logfn)
% Compute the second spectrum S⁽²⁾(f, f_ref) following Seidler & Solin (1996).
%
% Method:
%   1. Divide sig into Nsegs non-overlapping segments of length L = floor(N/Nsegs).
%   2. For each segment k, compute its FFT and extract the bandpass power
%      P_k = sum of |X(f)|² over bins within [fref-BW/2, fref+BW/2].
%      BW=0 means auto: use fs/L (one FFT bin width).
%   3. The sequence P_1,...,P_Nsegs is a time series of power fluctuations
%      sampled at rate fs/L (one value per segment).
%   4. Compute the PSD of P_k using Welch's method -> S⁽²⁾(f).
%   5. Fit a power law S⁽²⁾ ~ f^{-alpha2} in log-log space.
%
% Returns:
%   f2     — frequency axis of S⁽²⁾ (Hz)
%   S2     — second spectrum (V⁴/Hz)
%   Pk     — bandpass power time series (V²), length Nsegs
%   alpha2 — fitted slope of S⁽²⁾
%   C2     — log10 intercept of fit (S2(1Hz) = 10^C2)

    sig   = sig(:);
    N     = length(sig);
    L     = floor(N / Nsegs);   % samples per segment

    if L < 8
        error('Segments too short (%d samples). Reduce Nsegs or increase N.', L);
    end

    % Frequency axis of per-segment FFT
    seg_fs  = fs;               % segment sampling rate = original fs
    df_seg  = seg_fs / L;       % frequency resolution within segment

    % Auto bandwidth: one FFT bin
    if BW <= 0
        BW = df_seg;
    end

    % Bin indices within the bandpass [fref-BW/2, fref+BW/2]
    f_lo   = max(0,    fref - BW/2);
    f_hi   = min(fs/2, fref + BW/2);
    bins   = find(((0:L-1)*df_seg >= f_lo) & ((0:L-1)*df_seg <= f_hi));

    if isempty(bins)
        error('No FFT bins fall within [%.4g, %.4g] Hz. Increase BW or adjust f_ref.', ...
            f_lo, f_hi);
    end
    logfn(sprintf('[S2] f_ref=%.4g Hz  BW=%.4g Hz  bins=%d  L=%d  Nsegs=%d', ...
        fref, BW, length(bins), L, Nsegs));

    % --- Step 1-2: compute P_k for each segment ---
    % A Hanning window is applied to each segment before the FFT to reduce
    % spectral leakage from the carrier into adjacent bins. The window
    % reduces the amplitude of each bin, so we correct using the Effective
    % Noise Bandwidth (ENBW). For a Hanning window:
    %   ENBW = sum(w^2) / (mean(w))^2 / L = 1.5  (exact for Hanning)
    % The PSD normalisation becomes: P_k = sum(|X_w(f)|^2) / (L * fs * ENBW_corr)
    % where ENBW_corr = sum(w^2) / L  (per-bin power correction factor).
    seg_win      = 0.5*(1 - cos(2*pi*(0:L-1)'/(L-1)));  % Hanning window
    win_power    = sum(seg_win.^2);     % used in ENBW normalisation

    Pk = zeros(Nsegs, 1);
    for k = 1:Nsegs
        seg        = sig((k-1)*L+1 : k*L);
        seg        = seg - mean(seg);               % remove DC within segment
        seg_w      = seg .* seg_win;                % apply Hanning window
        Fseg       = fft(seg_w, L);
        % Normalise to PSD: divide by fs * win_power (ENBW correction)
        Pk(k)      = sum(abs(Fseg(bins)).^2) / (seg_fs * win_power);
    end

    % --- Step 3-4: PSD of P_k sequence ---
    % P_k is sampled at rate  f_Pk = fs/L  (one value per segment duration L/fs)
    f_Pk   = fs / L;
    Pk_c   = Pk - mean(Pk);     % remove mean (not interested in DC of Pk)

    % Use Welch on Pk with 50% overlap, Hanning window
    % Number of Welch segments: use sqrt(Nsegs) sub-segments, minimum 4
    Nsub   = max(4, floor(sqrt(Nsegs)));
    Lsub   = floor(Nsegs / Nsub);
    if Lsub < 4
        Nsub = max(1, floor(Nsegs/4));
        Lsub = floor(Nsegs / Nsub);
    end

    win    = 0.5*(1 - cos(2*pi*(0:Lsub-1)'/(Lsub-1)));  % Hanning
    sumw2  = sum(win.^2);
    S2_acc = zeros(Lsub, 1);
    den    = 0;
    ptr    = 1;
    n_avg  = 0;

    while ptr + Lsub - 1 <= Nsegs
        seg2    = Pk_c(ptr : ptr+Lsub-1) .* win;
        F2      = fft(seg2, Lsub);
        S2_acc  = S2_acc + abs(F2).^2;
        den     = den + sumw2;
        ptr     = ptr + max(1, floor(Lsub/2));  % 50% overlap
        n_avg   = n_avg + 1;
    end

    if den > 0
        S2_full = S2_acc * Lsub / (den * f_Pk);
    else
        S2_full = S2_acc;
    end

    % One-sided spectrum, positive frequencies only
    nhalf  = floor(Lsub/2);
    f2     = (1:nhalf)' * (f_Pk / Lsub);
    S2     = 2 * S2_full(2:nhalf+1);   % factor 2 for one-sided

    logfn(sprintf('[S2] Welch: %d averages  f_Pk=%.4g Hz  df2=%.4g Hz', ...
        n_avg, f_Pk, f_Pk/Lsub));

    % --- Step 5: fit power law S2 ~ f^{-alpha2} ---
    valid  = f2 > 0 & S2 > 0 & isfinite(S2);
    if sum(valid) >= 3
        p      = polyfit(log10(f2(valid)), log10(S2(valid)), 1);
        alpha2 = -p(1);
        C2     =  p(2);
    else
        alpha2 = NaN;
        C2     = NaN;
        logfn('[S2] WARNING: too few valid bins for slope fit.');
    end

    logfn(sprintf('[S2] alpha2 = %.3f   S2(1Hz) = %.4e V^4/Hz', ...
        alpha2, 10^C2));
end
