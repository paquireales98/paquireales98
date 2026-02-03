function write_PROFILE_DAT(C, file_path, theta_init, conc_init)
% WRITE_PROFILE_DAT  Genera el archivo PROFILE.DAT para HYDRUS-1D
% con condición inicial en CONTENIDO DE AGUA (theta).
%
% Genera una malla de 101 nodos desde 0 hasta -50 cm (paso 0.5 cm),
% compatible con el proyecto de referencia, y escribe:
%
%   - Geometría (x)
%   - Estado inicial (theta)
%   - Material, capa, parámetros de dispersión (fijos por ahora)
%   - Temperatura (constante)
%   - Concentraciones iniciales de los solutos
%   - Nodos de observación a partir de C.observation_nodes_cm
%
% Uso:
%   write_PROFILE_DAT(C, file_path)
%   write_PROFILE_DAT(C, file_path, theta_init)
%   write_PROFILE_DAT(C, file_path, theta_init, conc_init)
%
% Entradas:
%   C          : struct de configuración (salida de config.m)
%   file_path  : ruta completa donde escribir 'PROFILE.DAT'
%   theta_init : vector Nnodes×1 con contenido volumétrico inicial [m3/m3].
%                Si se omite:
%                  - se usa un valor uniforme basado en θ_FC y θ_r
%   conc_init  : matriz Nnodes×NS con concentraciones iniciales (solutos).
%                Si se omite:
%                    - todas las profundidades a 0
%                    - nodo superficial (k=1) = C.profile_dat.Conc_n(:)'

    % ---------------- Parámetros de malla ----------------
    Nnodes = C.perfil.n_nodes;     
    z_top  = C.perfil.z_top;       
    z_bot  = C.perfil.z_bottom;
    dz     = (z_top - z_bot)/(Nnodes - 1);  % debería ser 0.5 cm
    z_nodes_cm = linspace(z_top, z_bot, Nnodes)'; % Genera vector columna exacto

    % ---------------- Estado inicial de theta ----------------
    NS = C.selector_in.NS;  % número de solutos (en tu config es 3)

    if nargin < 3 || isempty(theta_init)
        theta_init = C.fao.theta_fc * ones(Nnodes,1);
        theta_init = theta_init(:);
    end
    
    % Asegurar tamaño correcto si cambia la malla entre simulaciones
    if length(theta_init) ~= Nnodes
        % Si la malla cambió, interpolamos o reseteamos
        theta_init = C.fao.theta_fc * ones(Nnodes,1); 
    end

    % ---------------- Concentraciones iniciales ---------- 
    if nargin < 4 || isempty(conc_init)
        conc_init = zeros(Nnodes, NS);
        % Concentración de fondo base (opcional, ej. 0.0)
        
        % Nodo superficial: usar C.profile_dat.Conc_n
        if isfield(C,'profile_dat') && isfield(C.profile_dat,'Conc_n')
            ctop = C.profile_dat.Conc_n(:).';
            % Ajustar dimensiones si NS cambió
            if length(ctop) < NS, ctop(end+1:NS) = 0; end
            if length(ctop) > NS, ctop = ctop(1:NS); end

            % conc_init(1,:) = ctop;             %con esta línea aplicariamos concentración inicial solo en la capa superficial del suelo
            
            conc_init = repmat(ctop, Nnodes, 1); %con esta línea, cargamos todo el perfil del suelo con la misma concentracion inicial
        end
    else
        % Validación de tamaño
        if size(conc_init,1) ~= Nnodes || size(conc_init,2) ~= NS
             % Si no cuadra, reseteamos a ceros para evitar crash
             conc_init = zeros(Nnodes, NS);
        end
    end

    % ---------------- Nodos de observación ----------------
    if isfield(C,'observation_nodes_cm')
        z_obs = C.observation_nodes_cm(:);
        % Buscar índices más cercanos
        idx_obs = zeros(size(z_obs));
        for i = 1:length(z_obs)
            [~, idx_obs(i)] = min(abs(z_nodes_cm - z_obs(i)));
        end
        idx_obs = unique(idx_obs); % Evitar duplicados
    else
        idx_obs = round(linspace(1, Nnodes, 5)); % Fallback genérico
    end
    Nobs = numel(idx_obs);

    % ---------------- Escribir archivo ----------------------
    fid = fopen(file_path, 'w');
    if fid == -1, error('No se pudo abrir %s', file_path); end
    cleaner = onCleanup(@() fclose(fid));

    fprintf(fid, 'Pcp_File_Version=4\n');
    fprintf(fid, '    2\n');
    % Geometría simplificada (1D vertical)
    fprintf(fid, '    1  %e  1.000000e+000  1.000000e+000\n', z_top);
    fprintf(fid, '    2  %e  1.000000e+000  1.000000e+000\n', z_bot);

    fprintf(fid, '%5d    1%5d    1 x         h      Mat  Lay      Beta           Axz            Bxz            Dxz          Temp          Conc \n', ...
            Nnodes, NS);

    Mat  = 1; Lay  = 1; Beta = 0.0; Axz  = 1.0; Bxz  = 1.0; Dxz  = 1.0; Temp = 20;

    for k = 1:Nnodes
        fprintf(fid, '%5d %12.6e %12.6e %4d %4d %12.6e %12.6e %12.6e %12.6e %12.6e %12.6e', ...
            k, z_nodes_cm(k), theta_init(k), Mat, Lay, Beta, Axz, Bxz, Dxz, Temp);
        
        for s = 1:NS
            fprintf(fid, ' %12.6e', conc_init(k,s));
        end
        fprintf(fid, '\n');
    end

    fprintf(fid, '%5d\n', Nobs);
    for i = 1:Nobs
        fprintf(fid, '%5d', idx_obs(i));
    end
    fprintf(fid, '\n');
end