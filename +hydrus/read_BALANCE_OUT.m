function balance = read_BALANCE_OUT(work_dir)
% READ_BALANCE_OUT: Lee balance de masa del archivo BALANCE.OUT
%
% Entrada:
%   work_dir - Carpeta con archivos de salida de HYDRUS
%
% Salida:
%   balance - Struct con:
%       .time      - Vector de tiempos [días]
%       .vTop      - Flujo superior [cm] (acumulado)
%       .vRoot     - Absorción radicular [cm] (acumulado)
%       .vBot      - Flujo inferior [cm] (acumulado)
%       .WatVolume - Volumen de agua en el perfil [cm]
%       .Sum       - Balance [cm]
%       .vTopR     - Tasa flujo superior [cm/d]
%       .vRootR    - Tasa absorción [cm/d]
%       .vBotR     - Tasa flujo inferior [cm/d]

filepath = fullfile(work_dir, 'BALANCE.OUT');

if ~exist(filepath, 'file')
    error('Archivo no encontrado: %s', filepath);
end

% Leer archivo completo
opts = detectImportOptions(filepath, 'FileType', 'text');
opts.Delimiter = {' ', '\t'};
opts.ConsecutiveDelimitersRule = 'join';
opts.LeadingDelimitersRule = 'ignore';

% Leer como tabla
try
    T = readtable(filepath, opts);
    
    % Identificar columnas (pueden variar según configuración)
    balance = struct();
    
    % Columna 1: Time
    if width(T) >= 1
        balance.time = T{:, 1};
    end
    
    % Columnas típicas de BALANCE.OUT:
    % Time | Area | W-volume | vTop | vRoot | vBot | Sum | ... (versión básica)
    % O con tasas: Time | vTopR | vRootR | vBotR | vTop | vRoot | vBot | WatVolume | Sum
    
    % Detectar por nombres de columnas o número
    col_names = T.Properties.VariableNames;
    
    % Buscar columnas clave
    if any(contains(col_names, 'vTop', 'IgnoreCase', true))
        idx = find(contains(col_names, 'vTop', 'IgnoreCase', true), 1);
        balance.vTop = T{:, idx};
    end
    
    if any(contains(col_names, 'vRoot', 'IgnoreCase', true))
        idx = find(contains(col_names, 'vRoot', 'IgnoreCase', true), 1);
        balance.vRoot = T{:, idx};
    end
    
    if any(contains(col_names, 'vBot', 'IgnoreCase', true))
        idx = find(contains(col_names, 'vBot', 'IgnoreCase', true), 1);
        balance.vBot = T{:, idx};
    end
    
    if any(contains(col_names, 'Volume', 'IgnoreCase', true))
        idx = find(contains(col_names, 'Volume', 'IgnoreCase', true), 1);
        balance.WatVolume = T{:, idx};
    end
    
    % Si no encuentra por nombre, usar posiciones típicas
    if width(T) >= 8 && ~isfield(balance, 'vTop')
        balance.vTopR = T{:, 2};   % Tasa
        balance.vRootR = T{:, 3};
        balance.vBotR = T{:, 4};
        balance.vTop = T{:, 5};    % Acumulado
        balance.vRoot = T{:, 6};
        balance.vBot = T{:, 7};
        balance.WatVolume = T{:, 8};
        if width(T) >= 9
            balance.Sum = T{:, 9};
        end
    end
    
    fprintf('✓ BALANCE.OUT leído: %d pasos temporales\n', length(balance.time));
    
catch ME
    error('Error leyendo BALANCE.OUT: %s', ME.message);
end
end


function tlevel = read_TLEVEL_OUT(work_dir)
% READ_TLEVEL_OUT: Lee información temporal del archivo T_LEVEL.OUT
%
% Entrada:
%   work_dir - Carpeta con archivos de salida de HYDRUS
%
% Salida:
%   tlevel - Struct con información de cada paso temporal

filepath = fullfile(work_dir, 'T_LEVEL.OUT');

if ~exist(filepath, 'file')
    error('Archivo no encontrado: %s', filepath);
end

opts = detectImportOptions(filepath, 'FileType', 'text');
opts.Delimiter = {' ', '\t'};
opts.ConsecutiveDelimitersRule = 'join';
opts.LeadingDelimitersRule = 'ignore';

try
    T = readtable(filepath, opts);
    
    tlevel = struct();
    tlevel.Time = T{:, 1};
    tlevel.data = T;  % Guardar tabla completa
    
    fprintf('✓ T_LEVEL.OUT leído: %d registros\n', height(T));
    
catch ME
    error('Error leyendo T_LEVEL.OUT: %s', ME.message);
end
end


function run_info = read_RUN_INF_OUT(work_dir)
% READ_RUN_INF_OUT: Lee resumen de ejecución del archivo Run_Inf.out
%
% Entrada:
%   work_dir - Carpeta con archivos de salida de HYDRUS
%
% Salida:
%   run_info - Struct con información de la ejecución

filepath = fullfile(work_dir, 'Run_Inf.out');

if ~exist(filepath, 'file')
    warning('Archivo no encontrado: %s', filepath);
    run_info = struct();
    return;
end

fid = fopen(filepath, 'r');
run_info = struct();
run_info.raw_text = {};

try
    while ~feof(fid)
        tline = fgetl(fid);
        run_info.raw_text{end+1} = tline; %#ok<AGROW>
        
        % Buscar información clave
        if contains(tline, 'Time step')
            tokens = regexp(tline, '(\d+)', 'tokens');
            if ~isempty(tokens)
                run_info.n_time_steps = str2double(tokens{1}{1});
            end
        end
        
        if contains(tline, 'Convergence')
            if contains(tline, 'OK')
                run_info.converged = true;
            else
                run_info.converged = false;
            end
        end
    end
    
    fclose(fid);
    fprintf('✓ Run_Inf.out leído\n');
    
catch ME
    fclose(fid);
    warning('Error leyendo Run_Inf.out: %s', ME.message);
end
end