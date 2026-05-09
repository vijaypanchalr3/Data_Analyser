classdef Device

    properties
        % metadata
        name = "test";
        type = "";
        batch = "1,1";
        logfile;


        % constants
        eps0 = 8.854187817e-12;
        e    = 1.602176634e-19;

        epsr_hBN  = 3.3;
        epsr_SiO2 = 3.9;

        d_t_hBN
        d_b_hBN
        d_SiO2

        % Capacitances
        Ctg_geom
        Cbg_geom

        Ctg_qh
        Cbg_qh
        
        
        useQH = false   % switch

        Vtg0 = 0
        Vbg0 = 0

        Vtg
        Vbg
        Rxx

        n_cm2
        D_Vnm

        % boolians
        isloffilecreated = false;
    end

    methods
        %% Constructor (define device once)
        function obj = Device(type, name, batch)
            obj.type = type;
            obj.name = name;
            obj.batch  = batch;



            % obj.logAction()
        end


        function logAction(obj, actionName, info)
            if obj.isloffilecreated ||  isfile(obj.logfile)
                fid = fopen(obj.logfile, 'a');
    
                fprintf(fid, '\n[%s] %s\n', datestr(now), actionName);
    
                if nargin > 2 && ~isempty(info)
                    fprintf(fid, '%s\n', info);
                end
            else
                cleanName = regexprep(obj.name, '[^a-zA-Z0-9]', '_');
                cleanTag  = regexprep(obj.batch,        '[^a-zA-Z0-9]', '_');
                obj.logfile = [cleanName '_batch-' cleanTag '.txt'];
                fid = fopen(obj.logfile, 'a');
                
            end
                

            fclose(fid);
        end
        
        function loadData(obj, basepath)
            addpath('C:\Users\IISC\OneDrive\Documents\lab data\Vijay\WTGW2\other\m_files')
            cd(basepath);





            [listFolds, listFolds_n, total_folders] = func_read_folders(basepath);

            for i=1:1:total_folders-1
                cd(basepath);
                cd(sprintf('%0.0f', listFolds_n(i) ) );
                y=dlmread('Rvg.asc');
            
                vbg = [vbg dlmread('Vg.txt')]; %% top gate voltage
            
                 (y(1,1)>0)
                    vg = y(:,1); %back gate voltage
                    %vg = min(Vbg):n:max(Vbg); %interpolating back gate voltage
                    rxx = [rxx y(:,2)]; rxx(rxx==0)=0.01;% Rxx data;
                    rxy = [rxy y(:,4)]; rxy(rxy==0)=0.01;% Rxy data;
                vtg = y(:,1); %  back gate voltage
            end
            disp('Data analysed');

        end
    end

end