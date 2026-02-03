function data = read_hydrus_output(project_dir, output_type, nodes)
% READ_HYDRUS_OUTPUT Lee archivos de salida de HYDRUS-1D
%
% Esta función lee y parsea los archivos de salida generados por HYDRUS-1D
% después de una simulación exitosa.
%
% Sintaxis:
%   data = read_hydrus_output(project_dir, output_type)
%   data = read_hydrus_output(project_dir, output_type, nodes)
%
% Entradas:
%   project_dir - Directorio del proyecto HYDRUS con archivos de salida
%   output_type - Tipo de archivo a leer:
%                 'obs_node'  - Datos de nodos de observación (OBS_NODE.OUT)
%                 't_level'   - Balance de masa temporal (T_LEVEL.OUT)
%                 'nod_inf'   - Información detallada de nodos (NOD_INF.OUT)
%                 'solute1'   - Concentraciones del soluto 1 (SOLUTE1.OUT)
%                 'solute2'   - Concentraciones del soluto 2 (SOLUTE2.OUT)
%                 'solute3'   - Concentraciones del soluto 3 (SOLUTE3.OUT)
%                 'run_inf'   - Información de la ejecución (RUN_INF.OUT)
%   nodes       - (Opcional) Nodos específicos a extraer (para obs_node)
%                 Si no se especifica, se leen todos los nodos
%
% Salidas:
%   data - Estructura con los datos leídos, dependiendo del output_type:
%          
%          Para 'obs_node':
%            .time       - Vector de tiempos [días]
%            .depth      - Vector de profundidades [cm]
%            .h          - Matriz de presiones [cm] (tiempo x profundidad)
%            .theta      - Matriz de contenido de agua [-] (tiempo x profundidad)
%            .flux       - Matriz de flujos [cm/día] (tiempo x profundidad)
%            .temp       - Matriz de temperaturas [°C] (tiempo x profundidad)
%            .conc       - Estructura con concentraciones de solutos
%          
%          Para 't_level':
%            .time       - Vector de tiempos [días]
%            .rTop       - Flujo superior [cm]
%            .rRoot      - Extracción por raíces [cm]
%            .vTop       - Volumen acumulado superior [cm]
%            .vRoot      - Volumen acumulado por raíces [cm]
%            .vBot       - Volumen acumulado inferior [cm]
%            .volume     - Volumen de agua en el perfil [cm]
%
% Ejemplos:
%   % Leer datos de nodos de observación
%   data = read_hydrus_output('C:\sim_riego3', 'obs_node');
%   plot(data.time, data.theta(:,1));  % Humedad del primer nodo vs tiempo
%   
%   % Leer balance de masa
%   data = read_hydrus_output('C:\sim_riego3', 't_level');
%   plot(data.time, data.volume);  % Evolución del volumen total
%
%   % Leer concentraciones de nitrato
%   data = read_hydrus_output('C:\sim_riego3', 'solute3');
%   imagesc(data.time, data.depth, data.conc');  % Mapa de concentraciones

% =========================================================================
% VALIDACIÓN DE ENTRADAS
% =========================================================================
if nargin < 2
    error('Se requieren al menos 2 argumentos: project_dir y output_type');
end

if nargin < 3
    nodes = [];
end

% Validar directorio
if ~exist(project_dir, 'dir')
    error('El directorio no existe: %s', project_dir);
end

% Validar output_type
valid_types = {'obs_node', 't_level', 'nod_inf', 'solute1', 'solute2', 'solute3', 'run_inf'};
if ~any(strcmp(output_type, valid_types))
    error('output_type no válido. Opciones: %s', strjoin(valid_types, ', '));
end

% =========================================================================
% DETERMINAR ARCHIVO A LEER
% =========================================================================
switch lower(output_type)
    case 'obs_node'
        filename = 'Obs_Node.out';
    case 't_level'
        filename = 'T_Level.out';
    case 'nod_inf'
        filename = 'Nod_Inf.out';
    case 'solute1'
        filename = 'solute1.out';
    case 'solute2'
        filename = 'solute2.out';
    case 'solute3'
        filename = 'solute3.out';
    case 'run_inf'
        filename = 'Run_Inf.out';
end

filepath = fullfile(project_dir, filename);

% Verificar que el archivo existe
if ~exist(filepath, 'file')
    error('El archivo de salida no existe: %s\nAsegúrate de haber ejecutado HYDRUS primero.', filepath);
end

fprintf('Leyendo: %s\n', filename);

% =========================================================================
% LEER DATOS SEGÚN EL TIPO
% =========================================================================
switch lower(output_type)
    case 'obs_node'
        data = read_obs_node(filepath, nodes);
    case 't_level'
        data = read_t_level(filepath);
    case {'solute1', 'solute2', 'solute3'}
        data = read_solute(filepath);
    case 'run_inf'
        data = read_run_inf(filepath);
    otherwise
        error('Tipo de archivo no implementado aún: %s', output_type);
end

fprintf('✓ Datos leídos exitosamente\n');

end

% =========================================================================
% FUNCIONES AUXILIARES PARA LEER CADA TIPO DE ARCHIVO
% =========================================================================

function data = read_obs_node(filepath, nodes)
% Lee el archivo Obs_Node.out con datos de nodos de observación

try
    fid = fopen(filepath, 'r');
    if fid == -1
        error('No se pudo abrir el archivo');
    end
    
    % Saltar las primeras 3 líneas del encabezado
    for i = 1:3
        fgetl(fid);
    end
    
    % Leer línea de tiempos: "Time [days]          1"
    time_line = fgetl(fid);
    
    % Extraer tiempos (todo después de "]")
    idx = strfind(time_line, ']');
    if ~isempty(idx)
        time_str = strtrim(time_line(idx+1:end));
        times = str2num(time_str);
    else
        times = [];
    end
    
    n_times = length(times);
    
    if n_times == 0
        data = struct('time', [], 'node', [], 'h', [], 'theta', [], 'temp', []);
        fprintf('  Tiempos: 0, Nodos: 0\n');
        fclose(fid);
        return;
    end
    
    % Saltar línea en blanco
    fgetl(fid);
    
    % Leer línea de nodos: "Node number          1          10         20 ..."
    node_line = fgetl(fid);
    idx = strfind(node_line, 'r');  % Buscar final de "number"
    if ~isempty(idx)
        node_str = strtrim(node_line(idx+1:end));
        node_numbers = str2num(node_str);
    else
        node_numbers = [];
    end
    
    n_nodes = length(node_numbers);
    
    if n_nodes == 0
        data = struct('time', times, 'node', [], 'h', [], 'theta', [], 'temp', []);
        fprintf('  Tiempos: %d, Nodos: 0\n', n_times);
        fclose(fid);
        return;
    end
    
    % Saltar línea en blanco
    fgetl(fid);
    
    % Inicializar matrices
    data.time = times;
    data.node = node_numbers;
    
    % Variables a leer (en orden según el archivo)
    variables = {'h', 'theta', 'Temp', 'Conc(1)', 'Conc(2)', 'Conc(3)'};
    var_names = {'h', 'theta', 'temp', 'conc1', 'conc2', 'conc3'};
    
    % Leer cada variable
    for v = 1:length(variables)
        line = fgetl(fid);
        
        if line == -1
            break;
        end
        
        % Buscar el final del nombre de la variable
        idx = strfind(line, ']');
        if isempty(idx)
            idx = strfind(line, ')');  % Para Conc(n)
        end
        
        if ~isempty(idx)
            % Extraer valores (matriz n_times x n_nodes)
            values_str = strtrim(line(idx+1:end));
            values = str2num(values_str);
            
            % Reshape a matriz (filas=tiempos, columnas=nodos)
            if length(values) == n_times * n_nodes
                data.(var_names{v}) = reshape(values, n_nodes, n_times)';
            else
                data.(var_names{v}) = nan(n_times, n_nodes);
            end
        else
            data.(var_names{v}) = nan(n_times, n_nodes);
        end
    end
    
    fclose(fid);
    
    % Si se especificaron nodos, filtrar
    if ~isempty(nodes)
        [~, idx] = ismember(nodes, node_numbers);
        idx = idx(idx > 0);  % Remover nodos no encontrados
        
        if ~isempty(idx)
            data.node = node_numbers(idx);
            data.h = data.h(:, idx);
            data.theta = data.theta(:, idx);
            if isfield(data, 'temp')
                data.temp = data.temp(:, idx);
            end
        end
    end
    
    fprintf('  Tiempos: %d, Nodos: %d\n', n_times, length(data.node));
    
catch ME
    if exist('fid', 'var') && fid ~= -1
        fclose(fid);
    end
    error('Error al leer Obs_Node.out: %s', ME.message);
end

end

function data = read_t_level(filepath)
% Lee el archivo T_Level.out con balance de masa temporal

try
    fid = fopen(filepath, 'r');
    if fid == -1
        error('No se pudo abrir el archivo');
    end
    
    % Saltar las primeras 3 líneas del encabezado
    for i = 1:3
        fgetl(fid);
    end
    
    % Leer línea de tiempos: "Time [days]          1"
    time_line = fgetl(fid);
    
    % Extraer tiempos (todo después de "]")
    idx = strfind(time_line, ']');
    if ~isempty(idx)
        time_str = strtrim(time_line(idx+1:end));
        times = str2num(time_str);
    else
        times = [];
    end
    
    n_times = length(times);
    fprintf('  Puntos temporales: %d\n', n_times);
    
    if n_times == 0
        data = struct('time', [], 'volume', [], 'vTop', [], 'vRoot', [], ...
                     'vBot', [], 'sum', [], 'rTop', [], 'rRoot', [], 'rBot', [], ...
                     'hTop', [], 'hRoot', [], 'hBot', []);
        fclose(fid);
        return;
    end
    
    % Saltar línea en blanco
    fgetl(fid);
    
    % Inicializar estructura de datos
    data.time = times;
    
    % Variables en orden según aparecen en el archivo
    variables = {'volume', 'vTop', 'vRoot', 'vBot', 'sum', 'rTop', 'rRoot', 'rBot', 'hTop', 'hRoot', 'hBot'};
    
    % Leer cada variable
    for v = 1:length(variables)
        line = fgetl(fid);
        
        if line == -1
            % Fin de archivo alcanzado
            break;
        end
        
        % Encontrar donde termina el nombre de la variable (después de "]")
        idx = strfind(line, ']');
        if ~isempty(idx)
            values_str = strtrim(line(idx+1:end));
            values = str2num(values_str);
            
            if length(values) == n_times
                data.(variables{v}) = values;
            else
                % Si no coincide el número de valores, llenar con NaN
                data.(variables{v}) = nan(1, n_times);
                if ~isempty(values)
                    data.(variables{v})(1:length(values)) = values;
                end
            end
        else
            % Si no encuentra "]", llenar con NaN
            data.(variables{v}) = nan(1, n_times);
        end
    end
    
    fclose(fid);
    
catch ME
    if exist('fid', 'var') && fid ~= -1
        fclose(fid);
    end
    error('Error al leer T_Level.out: %s', ME.message);
end

end

function data = read_solute(filepath)
% Lee archivos de salida de transporte de solutos

try
    fid = fopen(filepath, 'r');
    if fid == -1
        error('No se pudo abrir el archivo');
    end
    
    % Saltar las primeras 3 líneas del encabezado
    for i = 1:3
        fgetl(fid);
    end
    
    % Leer línea de tiempos: "Time [days]          1"
    time_line = fgetl(fid);
    
    % Extraer tiempos (todo después de "]")
    idx = strfind(time_line, ']');
    if ~isempty(idx)
        time_str = strtrim(time_line(idx+1:end));
        times = str2num(time_str);
    else
        times = [];
    end
    
    n_times = length(times);
    
    if n_times == 0
        data = struct('time', [], 'depth', [], 'conc', []);
        fprintf('  Tiempos: 0, Profundidades: 0\n');
        fclose(fid);
        return;
    end
    
    % Saltar línea en blanco
    fgetl(fid);
    
    % Leer línea de profundidades: "Depth [cm]           0          5         10 ..."
    depth_line = fgetl(fid);
    idx = strfind(depth_line, ']');
    if ~isempty(idx)
        depth_str = strtrim(depth_line(idx+1:end));
        depths = str2num(depth_str);
    else
        depths = [];
    end
    
    n_depths = length(depths);
    
    if n_depths == 0
        data = struct('time', times, 'depth', [], 'conc', []);
        fprintf('  Tiempos: %d, Profundidades: 0\n', n_times);
        fclose(fid);
        return;
    end
    
    % Saltar línea en blanco
    fgetl(fid);
    
    % Leer línea de concentraciones
    conc_line = fgetl(fid);
    
    % Extraer valores de concentración
    idx = strfind(conc_line, ']');
    if isempty(idx)
        idx = strfind(conc_line, ')');  % Por si es Conc(n)
    end
    
    if ~isempty(idx)
        conc_str = strtrim(conc_line(idx+1:end));
        conc_values = str2num(conc_str);
        
        % Reshape a matriz (filas=tiempos, columnas=profundidades)
        if length(conc_values) == n_times * n_depths
            conc = reshape(conc_values, n_depths, n_times)';
        else
            conc = nan(n_times, n_depths);
        end
    else
        conc = nan(n_times, n_depths);
    end
    
    fclose(fid);
    
    % Organizar datos
    data.time = times;
    data.depth = depths;
    data.conc = conc;
    
    fprintf('  Tiempos: %d, Profundidades: %d\n', n_times, n_depths);
    
catch ME
    if exist('fid', 'var') && fid ~= -1
        fclose(fid);
    end
    error('Error al leer archivo de soluto: %s', ME.message);
end

end

function data = read_run_inf(filepath)
% Lee el archivo Run_Inf.out con información de la ejecución

try
    fid = fopen(filepath, 'r');
    if fid == -1
        error('No se pudo abrir el archivo');
    end
    
    % Leer todo el contenido
    content = textscan(fid, '%s', 'Delimiter', '\n');
    fclose(fid);
    
    data.content = content{1};
    data.lines = length(data.content);
    
    fprintf('  Líneas leídas: %d\n', data.lines);
    
catch ME
    error('Error al leer Run_Inf.out: %s', ME.message);
end

end