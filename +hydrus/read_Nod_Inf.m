function nod = read_Nod_Inf(file_path)
% READ_NOD_INF  Lee el archivo Nod_Inf.out de HYDRUS-1D.
%
%   nod = read_Nod_Inf(file_path)
%
% Salida:
%   nod.t      : vector [Nt x 1] de tiempos [días]
%   nod.z      : vector [Nn x 1] de profundidades [cm] (negativas hacia abajo)
%   nod.head   : [Nn x Nt] carga de presión [cm]
%   nod.theta  : [Nn x Nt] contenido volumétrico [-]
%   nod.K      : [Nn x Nt] conductividad hidráulica [L/T]
%   nod.C      : [Nn x Nt] capacidad específica [1/L]
%   nod.flux   : [Nn x Nt] flujo [L/T]
%   nod.sink   : [Nn x Nt] término de extracción [1/T]
%   nod.kappa  : [Nn x Nt] Kappa [-]
%   nod.vKsTop : [Nn x Nt] v/KsTop [-]
%   nod.temp   : [Nn x Nt] temperatura [ºC]
%
%   nod.conc   : [Nn x Nt x Ns] concentraciones [M/L^3] (Conc(1..NS))
%   nod.sorb   : [Nn x Nt x Ns] cantidades sorbidas [M/M] o [M/L^3] (Sorb(1..NS)),
%                según cómo se haya definido en HYDRUS.
%
% Suposiciones:
%   - Formato estándar:
%       Time:   t
%       (línea en blanco)
%       Node  Depth  Head Moisture ...
%       [unidades]
%       (filas numéricas)
%       end
%
%   - Depth en HYDRUS ya está en cm y NEGATIVA hacia abajo (como en tu Nod_Inf).
%
% Si el número o la posición de columnas cambia, hay que ajustar los
% índices de columna en la zona marcada.

    if nargin < 1 || isempty(file_path)
        file_path = 'Nod_Inf.out';
    end
    if ~isfile(file_path)
        error('read_Nod_Inf: no se encontró el archivo:\n  %s', file_path);
    end

    txt   = fileread(file_path);
    lines = regexp(txt, '\r\n|\n', 'split');
    nL    = numel(lines);

    % Listas temporales
    t_list   = [];      % tiempos
    blocks   = {};      % cada bloque: struct(z, head, theta, K, C, flux, sink, kappa, vKsTop, temp, conc, sorb)

    i = 1;
    while i <= nL
        L = strtrim(lines{i});

        % --------- Detectar línea de tiempo: "Time:   0.0000" ----------        
        if startsWith(L, 'Time:', 'IgnoreCase', true)

            % ---- 1) Leer tiempo ----
            t_val = sscanf(L, 'Time:%f', 1);
            if isempty(t_val)
                tokens = regexp(L, 'Time:\s*([0-9E\+\-\.]+)', 'tokens', 'once');
                if ~isempty(tokens)
                    t_val = str2double(tokens{1});
                else
                    error('read_Nod_Inf: no se pudo leer el tiempo en la línea:\n%s', L);
                end
            end

            % Guardar tiempo
            t_list(end+1,1) = t_val; %#ok<AGROW>

            % ---- 2) Buscar la cabecera "Node Depth Head Moisture ..." ----
            % Avanzamos hasta encontrar una línea que contenga 'Node' y 'Depth'
            i = i + 1;
            header_idx = [];
            while i <= nL
                Lh = strtrim(lines{i});
                if contains(Lh, 'Node') && contains(Lh, 'Depth')
                    header_idx = i;
                    break;
                end
                i = i + 1;
            end

            if isempty(header_idx)
                error('read_Nod_Inf: no se encontró cabecera "Node ... Depth ..." tras Time=%.4g.', t_val);
            end

            % Tras la cabecera viene la línea de unidades, que también saltamos
            i = header_idx + 2;
            if i > nL
                error('read_Nod_Inf: formato inesperado tras la cabecera en Time=%.4g.', t_val);
            end

            % ---- 3) Leer bloque numérico hasta 'end' ----
            data_block = [];
            while i <= nL
                Lnum = strtrim(lines{i});

                if isempty(Lnum)
                    % Línea vacía -> puede ser separación, pero en tu ejemplo aparece 'end'
                    i = i + 1;
                    continue;
                end
                if strcmpi(Lnum, 'end')
                    % Fin del bloque para este tiempo
                    i = i + 1;
                    break;
                end

                % Solo intentamos leer líneas que empiezan por dígito, + o -
                if isempty(regexp(Lnum, '^[0-9\+\-]', 'once'))
                    % Línea no numérica inesperada -> fin de bloque
                    break;
                end

                nums = sscanf(Lnum, '%f');
                if isempty(nums)
                    % Nada que leer -> salir
                    break;
                end

                data_block = [data_block; nums.']; %#ok<AGROW>
                i = i + 1;
            end

            if isempty(data_block)
                warning('read_Nod_Inf: bloque vacío para Time=%.4g', t_val);
                continue;
            end

            % ---- 4) Extraer columnas relevantes ----
            % Esperamos al menos 11 columnas:
            % 1: Node, 2: Depth, 3: Head, 4: Moisture, 5: K,
            % 6: C, 7: Flux, 8: Sink, 9: Kappa, 10: v/KsTop, 11: Temp
            nCols = size(data_block,2);
            if nCols < 11
                error('read_Nod_Inf: se esperaban al menos 11 columnas en Nod_Inf (Time=%.4g).', t_val);
            end

            node   = data_block(:,1); %#ok<NASGU> % por si lo necesitas
            depth  = data_block(:,2);
            head   = data_block(:,3);
            theta  = data_block(:,4);
            K      = data_block(:,5);
            C      = data_block(:,6);
            flux   = data_block(:,7);
            sink   = data_block(:,8);
            kappa  = data_block(:,9);
            vKsTop = data_block(:,10);
            temp   = data_block(:,11);

            % --- 4b) Concentraciones y sorciones, si existen ---
            conc = [];
            sorb = [];
            if nCols > 11
                extra = nCols - 11;
                % Debe ser par: Ns concentraciones + Ns sorciones
                if mod(extra,2) ~= 0
                    warning(['read_Nod_Inf: número de columnas extra (%d) no es par. ' ...
                             'No se interpretan conc/sorb para Time=%.4g.'], extra, t_val);
                else
                    Ns = extra/2;
                    conc = data_block(:, 12 : 11+Ns);
                    sorb = data_block(:, 12+Ns : 11+2*Ns);
                end
            end

            blocks{end+1} = struct( ... %#ok<AGROW>
                'z',      depth, ...
                'head',   head, ...
                'theta',  theta, ...
                'K',      K, ...
                'C',      C, ...
                'flux',   flux, ...
                'sink',   sink, ...
                'kappa',  kappa, ...
                'vKsTop', vKsTop, ...
                'temp',   temp, ...
                'conc',   conc, ...
                'sorb',   sorb);

        else
            i = i + 1;
        end
    end

    % ------------------------------------------------------------------
    % 5) Montar matrices finales
    % ------------------------------------------------------------------
    if isempty(t_list)
        error('read_Nod_Inf: no se encontraron bloques "Time:" en Nod_Inf.out.');
    end

    z_ref = blocks{1}.z;
    Nn    = numel(z_ref);
    Nt    = numel(t_list);

    head_mat   = nan(Nn, Nt);
    theta_mat  = nan(Nn, Nt);
    K_mat      = nan(Nn, Nt);
    C_mat      = nan(Nn, Nt);
    flux_mat   = nan(Nn, Nt);
    sink_mat   = nan(Nn, Nt);
    kappa_mat  = nan(Nn, Nt);
    vKsTop_mat = nan(Nn, Nt);
    temp_mat   = nan(Nn, Nt);

    % Número de solutos (si los hay)
    Ns = size(blocks{1}.conc, 2);
    if Ns > 0
        conc_mat = nan(Nn, Nt, Ns);
        sorb_mat = nan(Nn, Nt, Ns);
    else
        conc_mat = [];
        sorb_mat = [];
    end

    for j = 1:Nt
        bj = blocks{j};

        % Comprobar que la malla es la misma en todos los tiempos
        if numel(bj.z) ~= Nn || any(abs(bj.z - z_ref) > 1e-6)
            error('read_Nod_Inf: la malla (Depth) cambia entre tiempos. Revisar Nod_Inf.out.');
        end

        head_mat(:,j)   = bj.head;
        theta_mat(:,j)  = bj.theta;
        K_mat(:,j)      = bj.K;
        C_mat(:,j)      = bj.C;
        flux_mat(:,j)   = bj.flux;
        sink_mat(:,j)   = bj.sink;
        kappa_mat(:,j)  = bj.kappa;
        vKsTop_mat(:,j) = bj.vKsTop;
        temp_mat(:,j)   = bj.temp;

        if Ns > 0
            % Por seguridad, comprobar tamaño por si acaso
            if size(bj.conc,2) ~= Ns || size(bj.sorb,2) ~= Ns
                error('read_Nod_Inf: el número de solutos (Ns) cambia entre tiempos.');
            end
            conc_mat(:,j,:) = bj.conc;
            sorb_mat(:,j,:) = bj.sorb;
        end
    end

    nod = struct();
    nod.t      = t_list;     % [días]
    nod.z      = z_ref;      % [cm], ya negativas hacia abajo en HYDRUS
    nod.head   = head_mat;   % [cm]
    nod.theta  = theta_mat;  % [-]
    nod.K      = K_mat;      % [L/T]
    nod.C      = C_mat;      % [1/L]
    nod.flux   = flux_mat;   % [L/T]
    nod.sink   = sink_mat;   % [1/T]
    nod.kappa  = kappa_mat;  % [-]
    nod.vKsTop = vKsTop_mat; % [-]
    nod.temp   = temp_mat;   % [ºC]

    nod.conc   = conc_mat;   % [Nn x Nt x Ns]
    nod.sorb   = sorb_mat;   % [Nn x Nt x Ns]
end