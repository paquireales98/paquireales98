function sensor_data = calc_virtual_sensors(C, theta_matrix, z_nodes_cm)
% CALC_VIRTUAL_SENSORS Calcula la serie horaria de humedad en sensores virtuales.
%
% Realiza una integración numérica del perfil de humedad sobre el rango
% de influencia definido en C.sensors, para CADA paso de tiempo.
%
% Entradas:
%   C            : Configuración (debe tener C.sensors)
%   theta_matrix : Matriz [Nodos x Tiempo]. Contenido de agua.
%   z_nodes_cm   : Vector [Nodos x 1]. Profundidad (puede ser negativo).
%
% Salida:
%   sensor_data  : Struct array donde .values es un vector [1 x Tiempo]
%                  con el promedio volumétrico para cada instante.

    if ~isfield(C, 'sensors') || isempty(C.sensors)
        sensor_data = [];
        return;
    end
    
    % --- 1. Preparación de Geometría ---
    z_nodes_cm = z_nodes_cm(:);
    
    % Trabajamos con profundidad ABSOLUTA POSITIVA (0, 10, 20...)
    % para evitar confusiones con los signos de HYDRUS.
    z_abs = abs(z_nodes_cm);
    
    % Ordenar nodos por profundidad (necesario para interpolación)
    [z_abs, sort_idx] = sort(z_abs);
    
    % Reordenar la matriz de theta para que coincida con z ordenado
    % theta_sorted será [Nodos x Tiempo]
    theta_sorted = theta_matrix(sort_idx, :);
    
    [n_nodes, n_times] = size(theta_sorted);
    
    % Límites físicos del perfil simulado
    z_profile_top = min(z_abs);
    z_profile_bot = max(z_abs);
    
    % Inicializar estructura de salida
    n_sensors = length(C.sensors);
    sensor_data = repmat(struct('ID', '', 'Depth', 0, 'values', zeros(1, n_times)), n_sensors, 1);
    
    % --- 2. Cálculo por Sensor ---
    for s = 1:n_sensors
        S = C.sensors(s);
        
        % Definir ventana de integración [Z_top, Z_bot]
        z_sens_top = S.Depth_cm - (S.Range_cm / 2);
        z_sens_bot = S.Depth_cm + (S.Range_cm / 2);
        
        % CLAMP: Ajustar a límites del dominio simulado
        z_sens_top = max(z_sens_top, z_profile_top);
        z_sens_bot = min(z_sens_bot, z_profile_bot);
        
        height_eff = z_sens_bot - z_sens_top;
        sensor_data(s).ID = S.ID;
        sensor_data(s).Depth = S.Depth_cm;
        
        if height_eff < 1e-4
            % Sensor fuera de rango o colapsado
            sensor_data(s).values = zeros(1, n_times);
            continue;
        end
        
        % Encontrar nodos que caen ESTRICTAMENTE dentro del sensor
        mask_inner = (z_abs > z_sens_top) & (z_abs < z_sens_bot);
        z_inner = z_abs(mask_inner);
        
        % --- 3. Bucle temporal (Hora a Hora) ---
        for t = 1:n_times
            theta_t = theta_sorted(:, t); % Perfil en el instante t
            
            % Valores en nodos interiores
            theta_inner = theta_t(mask_inner);
            
            % Interpolar valores exactos en los bordes del sensor
            % (Crucial si el borde del sensor cae entre dos nodos)
            theta_top_val = interp1(z_abs, theta_t, z_sens_top, 'linear');
            theta_bot_val = interp1(z_abs, theta_t, z_sens_bot, 'linear');
            
            % Construir vectores para integración
            z_integ     = [z_sens_top; z_inner; z_sens_bot];
            theta_integ = [theta_top_val; theta_inner; theta_bot_val];
            
            % Asegurar orden para trapz
            [z_integ, idx_int] = sort(z_integ);
            theta_integ = theta_integ(idx_int);
            
            % Integrar: [cm * cm3/cm3] = [cm de agua equivalente]
            water_content_cm = trapz(z_integ, theta_integ);
            
            % Promediar: [cm] / [cm] = [cm3/cm3]
            sensor_data(s).values(t) = water_content_cm / height_eff;
        end
    end
end