function nod_inf = read_NOD_INF_OUT(work_dir)
% READ_NOD_INF_OUT: Lee información de nodos (θ, h, K) del archivo NOD_INF.OUT
%
% Entrada:
%   work_dir - Carpeta con archivos de salida de HYDRUS
%
% Salida:
%   nod_inf - Struct con:
%       .time    - Vector de tiempos [días]
%       .z       - Profundidades de nodos [cm]
%       .theta   - Contenido volumétrico θ [cm³/cm³] (nodos x tiempos)
%       .h       - Potencial matricial h [cm] (nodos x tiempos)
%       .K       - Conductividad hidráulica [cm/d] (nodos x tiempos)
%       .C       - Capacidad específica [1/cm] (nodos x tiempos)
%       .Flux    - Flujo [cm/d] (nodos x tiempos)
%       .Sink    - Uptake radicular [1/d] (nodos x tiempos)

filepath = fullfile(work_dir, 'NOD_INF.OUT');

if ~exist(filepath, 'file')
    error('Archivo no encontrado: %s', filepath);
end

fid = fopen(filepath, 'r');
assert(fid > 0, 'No se pudo abrir: %s', filepath);

nod_inf = struct();

try
    % Leer cabecera (primeras líneas hasta encontrar datos)
    header_read = false;
    time_steps = [];
    
    while ~feof(fid)
        tline = fgetl(fid);
        
        % Buscar línea con "Time:"
        if contains(tline, 'Time:')
            % Extraer tiempo
            tokens = regexp(tline, 'Time:\s+([\d.eE+-]+)', 'tokens');
            if ~isempty(tokens)
                current_time = str2double(tokens{1}{1});
                time_steps(end+1) = current_time; %#ok<AGROW>
            end
            
            % Siguiente línea: cabecera de columnas
            tline = fgetl(fid);
            
            % Leer datos de este paso temporal
            data_block = [];
            while ~feof(fid)
                tline = fgetl(fid);
                
                % Si encontramos línea vacía o nueva "Time:", terminar bloque
                if isempty(strtrim(tline)) || contains(tline, 'Time:')
                    % Retroceder para que el siguiente loop la procese
                    if contains(tline, 'Time:')
                        fseek(fid, -length(tline)-2, 'cof');
                    end
                    break;
                end
                
                % Parsear línea de datos
                values = str2num(tline); %#ok<ST2NM>
                if ~isempty(values)
                    data_block = [data_block; values]; %#ok<AGROW>
                end
            end
            
            % Guardar datos
            if ~header_read
                % Primera vez: inicializar matrices
                n_nodes = size(data_block, 1);
                n_cols = size(data_block, 2);
                
                nod_inf.z = data_block(:, 2);  % Columna 2: profundidad
                nod_inf.theta = zeros(n_nodes, length(time_steps));
                nod_inf.h = zeros(n_nodes, length(time_steps));
                
                % Columnas opcionales (depende de configuración HYDRUS)
                if n_cols >= 5
                    nod_inf.K = zeros(n_nodes, length(time_steps));
                end
                if n_cols >= 6
                    nod_inf.C = zeros(n_nodes, length(time_steps));
                end
                if n_cols >= 7
                    nod_inf.Flux = zeros(n_nodes, length(time_steps));
                end
                if n_cols >= 8
                    nod_inf.Sink = zeros(n_nodes, length(time_steps));
                end
                
                header_read = true;
            end
            
            % Almacenar valores
            idx = length(time_steps);
            nod_inf.theta(:, idx) = data_block(:, 3);  % Columna 3: θ
            nod_inf.h(:, idx) = data_block(:, 4);      % Columna 4: h
            
            if size(data_block, 2) >= 5
                nod_inf.K(:, idx) = data_block(:, 5);
            end
            if size(data_block, 2) >= 6
                nod_inf.C(:, idx) = data_block(:, 6);
            end
            if size(data_block, 2) >= 7
                nod_inf.Flux(:, idx) = data_block(:, 7);
            end
            if size(data_block, 2) >= 8
                nod_inf.Sink(:, idx) = data_block(:, 8);
            end
        end
    end
    
    nod_inf.time = time_steps';
    
    fclose(fid);
    fprintf('✓ NOD_INF.OUT leído: %d nodos, %d tiempos\n', ...
            length(nod_inf.z), length(nod_inf.time));
    
catch ME
    fclose(fid);
    error('Error leyendo NOD_INF.OUT: %s', ME.message);
end
end