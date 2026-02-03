function C = config(lugar, v_cultivo, mes_siembra,controlador)
% =========================================================================
% CONFIG_SIM: Configuración de la simulación HYDRUS-1D
% Unidades HYDRUS: L=cm, T=días, M=mmol (obligatorias para todos los inputs)
% =========================================================================
import cfg.*
%% Rutas
C.paths.root_dir   = 'C:\sim_riego3';  % Carpeta de trabajo
C.paths.ref_rel    = 'ref_templates';                                   % Perfil base (PROFILE.DAT) relativo a root_dir
C.paths.hydrus_exec= 'C:/Program Files (x86)/PC-Progress/Hydrus-1D 4.xx/H1D_CALC.exe';

%% === configuraciones de simulación ===
C.sim.timebase = "day";        % "hour" o "day"
if C.sim.timebase == "hour"
    C.sim.dt_hours = 1;
else
    C.sim.dt_hours = 24;
end
C.sim.steps_per_day = 24 / C.sim.dt_hours;   % <-- Útil en todo el loop
C.stress_mode = 'hydrus'; % 'fao' (desactiva Feddes dentro de HYDRUS) o 'hydrus'
C.simulation_mode = "close_loop"; % "open_loop" - "close_loop"

%% configuraciones del controlador
if strcmp(controlador,"mpc")
    C.controlador.H_days = 7;      % 7..10
    C.controlador.H_steps = C.controlador.H_days * C.sim.steps_per_day;
    C.controlador.tipo = "MPC"; %tipo de controlador
elseif strcmp(controlador,"histeresis")
    C.controlador.lim_sup = 20;
    C.controlador.lim_inf = 5;
    C.controlador.tipo = "histeresis"; %tipo de controlador
elseif strcmp(controlador,"manual")
    % se define manualmente lo dias de riego y la concentración de
    % nutrientes en el riego, el tiempo y la cantidad
    C.controlador.tipo = "manual"; %tipo de controlador
end


%% cultivo y ubicación
C.cultivo.ubicacion = lugar; % "sevilla"--(bioalverde)[37°19'52.3"N 5°56'18.2"W], "huelva"--, "la colmena"--pimiento
C.cultivo.nombre = v_cultivo; % "lechuga", "pimiento", "acelga"
C.cultivo.mes_siembra = mes_siembra; % 1 al 12 de acuerdo al mes
C.cultivo.fecha_siembra = "12-04-2022"; % datos climáticos disponibles del 01-01-2020 al 
                                          % 31-12-2024

%% Nodos de observación (profundidades en cm; negativas hacia abajo)
C.observation_nodes_cm = -ones(1,50);
for i=1:length(C.observation_nodes_cm)
    C.observation_nodes_cm(i) = -i;
end

%% Archivo SELECTOR.IN
% BLOCK A: BASIC INFORMATION
C.selector_in.LUnit = "cm";
C.selector_in.TUnit = "days";  % "days" o "hours"
C.selector_in.MUnit = "mmol";
% BLOCK B: WATER FLOW INFORMATION
C.selector_in.maxIt = 10;

C.selector_in.hCritA_cm = -300;  % hCrA (cm) – límite de succión atmosférica
C.selector_in.hCritS_cm = 2;      % presión máx. superficial (encharcamiento)

% Condición de contorno inferior
C.bottom.mode          = 'free_drainage'; % drenaje libre

% parámetros del suelo
% evaluar si se usan los siguientes datos para usar una API de Rosetta y
% obtener los parámetros de la ecuación de Richards o usar previamente
% Rosetta para cargarlos a mano

% sandy claim loam (del catálogo de suelo de hydrus)

C.soil.theta_r = 0.1; % contenido de agua residual
C.soil.theta_s = 0.39; % punto de saturación
C.soil.alpha = 0.059; % (1/cm)
C.soil.n = 1.48;
C.soil.K_sat = 31.44; %(cm/d)

%% Parámetros de Feddes
% Parámetros Feddes ajustados para lechuga
C.selector_in.Feddes.P0 = -10;       % Sin anoxia hasta -10 cm
C.selector_in.Feddes.POpt = -33;     % Óptimo en CC (≈-33 cm)
C.selector_in.Feddes.P2H = -300;     % Alta demanda hasta -300 cm
C.selector_in.Feddes.P2L = -800;     % Baja demanda hasta -800 cm
C.selector_in.Feddes.P3 = -8000;     % Marchitez a -8000 cm (≈800 kPa)
C.selector_in.Feddes.r2H = 0.5;      % Demanda alta > 0.5 cm/d
C.selector_in.Feddes.r2L = 0.1;      % Demanda baja < 0.1 cm/d
%% Archivo PROFILE.DAT
C.bottom.head_value_cm = -300.0;          % (no se usa en free_drainage; se guarda por si se cambia)
C.profile_dat.Conc_n = [0.1 0 0.5];           % concentraciones iniciales de amonio, nitrito y nitrato [NH4 NO2 NO3] (en la capa superficial)



%% Archivo ATMOSPH.IN
if strcmp(controlador, "manual")
    C.atmosph_in.irrigation_events = [ ...
    struct('day',5,  'amount_mm',40.0, 'duration_hours',6, 'start_hour',3, 'cTop1',0.7, 'cTop2',0.7, 'cTop3',0.7), ...
    struct('day',12, 'amount_mm',16.0, 'duration_hours',4, 'start_hour',7, 'cTop1',0.7, 'cTop2',0.1, 'cTop3',0.2), ...
    struct('day',22, 'amount_mm',25.0, 'duration_hours',8, 'start_hour',10, 'cTop1',0.7, 'cTop2',0.1, 'cTop3',0.2) ...
    ];
end
C.atmosph_in.tTop = 20;  % temperatura del suelo a nivel superficial %revisar bien si hydrus ya lo hace si cuenta con la evaporacion y transpiración potencial
C.atmosph_in.TMax = 30; % temperatura diaria máxima
C.atmosph_in.Tmin = 15; % temperatura diaria mínima
C.atmosph_in.RHMean = 70; % humedad relativa media diaria

C.atmosph_in.irrigacion = 0; % lámina efectiva de riego en mm
C.atmosph_in.rain = 0; % precipitación efectiva
C.atmosph_in.evaporation = 0; % K_r*K_e*ET_o
C.atmosph_in.transp = 0; % K_s*K_cb*ET_o

%% Carga de parámetros de cultivo
C = cultivo(C,C.cultivo.nombre,C.cultivo.mes_siembra );
[C.fao.theta_fc, C.fao.theta_wp] = fao.theta_fc_wp_from_config(C);
E = fao.evap_layer_params(C.fao.theta_fc, C.fao.theta_wp, C.fao.Ze_m, "table");
C.fao.REW_mm = E.REW_mm;       % AFE
C.fao.TEW_mm = E.TEW_mm;       % AET
if C.fao.theta_fc < C.fao.theta_wp
    warning('theta_fc < theta_wp. Revisa h_theta_* en cultivo (FC≈33 kPa; WP≈1500 kPa).');
end

C.selector_in.lChem = true;
C.selector_in.NS = 3;              % Número de solutos, no estoy seguro si va en selector.in

% SOLUTO 1: AMONIO (NH4+)
C.atmosph_in.solute1 = struct();
C.atmosph_in.solute1.Name = 'NH4';
C.atmosph_in.solute1.Bulk_d = 1.5;              % Densidad aparente [g/cm³]
C.atmosph_in.solute1.DisperL = 5.0;             % Dispersividad longitudinal [cm]
C.atmosph_in.solute1.Difus_W = 0.0;             % Coef. difusión molecular agua [cm²/día]
C.atmosph_in.solute1.Difus_G = 0.0;             % Coef. difusión molecular gas [cm²/día]
C.atmosph_in.solute1.ChPar = [0.05, 0, 0, 0];   % [decay_NH4→NO2, 0, 0, 0]
% 0.05 d⁻¹ (nitrificación)

% SOLUTO 2: NITRITO (NO2-)
C.atmosph_in.solute2 = struct();
C.atmosph_in.solute2.Name = 'NO2';
C.atmosph_in.solute2.Bulk_d = 1.5;
C.atmosph_in.solute2.DisperL = 5.0;
C.atmosph_in.solute2.Difus_W = 0.0;
C.atmosph_in.solute2.Difus_G = 0.0;
C.atmosph_in.solute2.ChPar = [0.5, 0, 0, 0];    % [decay_NO2→NO3, 0, 0, 0]
% 0.5 d⁻¹ (nitrificación rápida)

% SOLUTO 3: NITRATO (NO3-)
C.atmosph_in.solute3 = struct();
C.atmosph_in.solute3.Name = 'NO3';
C.atmosph_in.solute3.Bulk_d = 1.5;
C.atmosph_in.solute3.DisperL = 5.0;
C.atmosph_in.solute3.Difus_W = 0.0;
C.atmosph_in.solute3.Difus_G = 0.0;
C.atmosph_in.solute3.ChPar = [0, 0, 0, 0];      % [0, 0, 0, 0] (sin degradación)
%% --- Guardado a .mat  -----------------------
outFile = 'configuraciones.mat';
save(outFile, 'C');
fprintf('Configuración guardada en: %s\n', outFile);
end