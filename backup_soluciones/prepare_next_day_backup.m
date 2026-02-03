function [theta_init, conc_init, h_final] = prepare_next_day(hydrus_work_dir)
% PREPARE_NEXT_DAY: Lee salidas de HYDRUS del día k y prepara condiciones
% iniciales para el día k+1
%
% Uso:
%   [theta_init, conc_init, h_final] = prepare_next_day(hydrus_work_dir)
%
% Entradas:
%   hydrus_work_dir - Carpeta donde están los outputs de HYDRUS del día k
%
% Salidas:
%   theta_init - Vector [Nnodos x 1] con contenido de agua final [m³/m³]
%   conc_init  - Matriz [Nnodos x NS] con concentraciones finales [M/L³]
%   h_final    - Vector [Nnodos x 1] con potencial matricial final [cm]
%
% Descripción:
%   Esta función lee Nod_Inf.out del día k, extrae el estado final
%   (último tiempo) y lo devuelve en formato listo para escribir
%   en PROFILE.DAT del día k+1.

fprintf('   Preparando condiciones iniciales para día siguiente...\n');

%% 1) Leer Nod_Inf.out
nod_inf_file = fullfile(hydrus_work_dir, 'Nod_Inf.out');

if ~exist(nod_inf_file, 'file')
    error('prepare_next_day: No se encuentra Nod_Inf.out en:\n  %s', nod_inf_file);
end

% Usar la función read_Nod_Inf que ya tienes
nod = hydrus.read_Nod_Inf(nod_inf_file);

%% 2) Extraer estado final (último tiempo)
% nod.t      : [Nt x 1] tiempos [días]
% nod.theta  : [Nn x Nt] contenido volumétrico [-]
% nod.head   : [Nn x Nt] carga de presión [cm]
% nod.conc   : [Nn x Nt x NS] concentraciones [M/L³]

Nt = length(nod.t);  % Número de tiempos guardados
Nn = length(nod.z);  % Número de nodos

if Nt == 0
    error('prepare_next_day: Nod_Inf.out no tiene datos temporales.');
end

% Tomar el último tiempo (final del día)
t_final = nod.t(end);
fprintf('     Tiempo final leído: %.4f días\n', t_final);

% Extraer perfiles finales
theta_init = nod.theta(:, end);    % [Nn x 1]
h_final    = nod.head(:, end);     % [Nn x 1]

%% 3) Extraer concentraciones finales
% nod.conc es [Nn x Nt x NS]
if ~isempty(nod.conc)
    NS = size(nod.conc, 3);  % Número de solutos
    conc_init = zeros(Nn, NS);
    
    for s = 1:NS
        conc_init(:, s) = nod.conc(:, end, s);  % [Nn x 1]
    end
    
    fprintf('     Concentraciones finales: %d solutos\n', NS);
else
    % Sin solutos, devolver matriz vacía
    conc_init = [];
    fprintf('     Sin solutos para transferir\n');
end

%% 4) Validación de datos
% Verificar que no haya NaN o valores fuera de rango físico
if any(isnan(theta_init))
    warning('prepare_next_day: θ final contiene NaN. Revisar simulación HYDRUS.');
end

if any(theta_init < 0) || any(theta_init > 1)
    warning('prepare_next_day: θ final fuera de rango [0,1]. Min=%.3f, Max=%.3f', ...
            min(theta_init), max(theta_init));
end

%% 5) Resumen
fprintf('     ✓ θ rango: [%.3f, %.3f]\n', min(theta_init), max(theta_init));
fprintf('     ✓ h rango: [%.1f, %.1f] cm\n', min(h_final), max(h_final));

if ~isempty(conc_init)
    for s = 1:size(conc_init, 2)
        fprintf('     ✓ Soluto %d rango: [%.4g, %.4g]\n', ...
                s, min(conc_init(:,s)), max(conc_init(:,s)));
    end
end

fprintf('     ✓ Condiciones iniciales preparadas para día k+1\n');

end