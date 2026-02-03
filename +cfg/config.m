function C = config(lugar, v_cultivo, mes_siembra, controlador)
% =========================================================================
% CONFIG_SIM: Configuración de la simulación HYDRUS-1D
% Unidades HYDRUS: L = cm, T = días, M = mmol (obligatorias para todos los inputs)
% Esta función construye la estructura C con todos los parámetros
% =========================================================================
import cfg.*

%% Rutas
C.paths.root_dir    = 'C:\Users\eridp\OneDrive\sim_riego';   % Carpeta raíz de trabajo (donde se corren las simulaciones)
C.paths.ref_rel     = 'ref_templates';   % Carpeta (relativa a root_dir) con los archivos plantilla originales de HYDRUS
C.paths.hydrus_exec = 'C:/Program Files (x86)/PC-Progress/Hydrus-1D 4.xx/H1D_CALC.exe';
                                         % Ruta completa al ejecutable de HYDRUS-1D

%% === Configuraciones generales de simulación ===
C.sim.timebase = "day";                 % Base temporal de la simulación de control: "hour" o "day"
if C.sim.timebase == "hour"
    C.sim.dt_hours = 1;                  % Duración del paso de simulación "lógico" usado por el controlador [h]
else
    C.sim.dt_hours = 24;                 % Si se trabaja en base diaria, un paso lógico son 24 h
end
C.sim.steps_per_day = 24 / C.sim.dt_hours;  % Número de pasos "lógicos" por día (útil en bucles de control)

C.stress_mode = 'hydrus';                % Modo de cálculo del estrés hídrico:
                                         %  'hydrus' -> Feddes dentro de HYDRUS
                                         %  'fao'    -> estrés calculado externamente (desactiva Feddes en HYDRUS)

C.simulation_mode = "close_loop";        % Modo de simulación: "open_loop" o "close_loop" (con realimentación)

%% ========================================================================
%  CONFIGURACIÓN DE SENSORES VIRTUALES (Humedad del Suelo)
%  ========================================================================
%  Simula la lectura de sensores tipo TDR/FDR/Capacitivos integrando el
%  contenido de agua en un volumen de influencia definido.

C.sensors = struct();

% --- SENSOR 1 ---
C.sensors(1).ID       = "S_15cm";
C.sensors(1).Depth_cm = 15.0;   % Profundidad central de instalación [cm]
C.sensors(1).Range_cm = 7.0;    % Rango de influencia vertical [cm]
                                % (Integra desde Depth - Range/2 hasta Depth + Range/2)

% --- SENSOR 2 ---
C.sensors(2).ID       = "S_20cm";
C.sensors(2).Depth_cm = 20.0;
C.sensors(2).Range_cm = 7.0;

% --- SENSOR 3 ---
C.sensors(3).ID       = "S_25cm";
C.sensors(3).Depth_cm = 25.0;
C.sensors(3).Range_cm = 7.0;

%% Configuraciones del controlador
if strcmp(controlador, "mpc")
    C.controlador.H_days  = 7;                             % Horizonte de predicción en días (7..10 típicamente)
    C.controlador.H_steps = C.controlador.H_days * C.sim.steps_per_day;
                                                           % Horizonte de predicción en número de pasos lógicos
    C.controlador.tipo    = "MPC";                         % Tipo de controlador: MPC
elseif strcmp(controlador, "histeresis")
    C.controlador.lim_sup = 20;                            % Límite superior de humedad (o variable elegida) para apagar riego
    C.controlador.lim_inf = 5;                             % Límite inferior de humedad para encender riego
    C.controlador.tipo    = "histeresis";                  % Tipo de controlador: histéresis
elseif strcmp(controlador, "manual")
    % En modo manual se definen a mano los días de riego, concentración de
    % nutrientes, tiempos y cantidades en otra parte del código.
    C.controlador.tipo    = "manual";                      % Tipo de controlador: manual
end

%% Cultivo y ubicación (NO MODIFICAR: gestionado externamente)
C.cultivo.ubicacion    = lugar;        % Ubicación del cultivo (ej. "sevilla", "huelva", "la colmena")
C.cultivo.nombre       = v_cultivo;    % Nombre del cultivo (ej. "lechuga", "pimiento", "acelga")
C.cultivo.mes_siembra  = mes_siembra;  % Mes de siembra (1..12)
C.cultivo.fecha_siembra = "11-04-2022";% Fecha de siembra (texto); rango de datos climáticos: 01-01-2020 a 31-12-2024

%% Nodos de observación (profundidades en cm; negativas hacia abajo)
C.observation_nodes_cm = -linspace(5,50,10);  % Vector de profundidades de nodos de observación [cm]
%% Discretización del perfil de suelo
C.perfil.z_top = 0;           % Profundidad superior [cm]
C.perfil.z_bottom = -200;     % Profundidad inferior [cm] (negativo hacia abajo)
C.perfil.n_nodes = 201;       % Número de nodos en el perfil

%% Archivo SELECTOR.IN
% --- BLOCK A: BASIC INFORMATION -----------------------------------------
C.selector_in.LUnit = "cm";             % Unidad de longitud usada en HYDRUS
C.selector_in.TUnit = "days";           % Unidad de tiempo ("days"); dt y tMax estarán en días
C.selector_in.MUnit = "mol";           % Unidad de masa para solutos

% Flags principales (se corresponden con el SELECTOR.IN de referencia)
C.selector_in.lWat    = true;           % Resolver flujo de agua
C.selector_in.lTemp   = false;          % Resolver transporte de calor (aquí desactivado)
C.selector_in.lSink   = true;           % Considerar extracción radicular
C.selector_in.lRoot   = true;          % Modelo explícito de crecimiento de raíces (aquí desactivado)
C.selector_in.lMeteo  = false;           % No usar archivo METEO.IN (en caso de que quiera usar ETo)
C.selector_in.lFluxes = true;           % Guardar flujos en salidas
                                         % (el resto de flags se pueden fijar en código que genere SELECTOR.IN)

% --- BLOCK B: WATER FLOW INFORMATION ------------------------------------
C.selector_in.maxIt  = 50;              % Máx. número de iteraciones por paso de tiempo (MaxIt)
C.selector_in.TolTh  = 0.01;            % Tolerancia en contenido de agua (TolTh)
C.selector_in.TolH   = 0.1;               % Tolerancia en carga de presión [cm] (TolH)

% Condición de contorno inferior (coherente con SELECTOR.IN de referencia)
C.bottom.mode          = 'free_drainage';  % Tipo de BC inferior: 'free_drainage' (FreeD = t en SELECTOR.IN)
C.bottom.head_value_cm = -150000.0;           % Valor de carga fija [cm] (no se usa en free_drainage, pero se guarda por si se cambia)

% Parámetros del suelo (van Genuchten-Mualem) según SELECTOR.IN de referencia
% thr, ths, Alfa, n, Ks, l
C.soil.theta_r = 0.10;                 % Contenido de agua residual thr [-]
C.soil.theta_s = 0.39;                 % Contenido de agua a saturación ths [-]
C.soil.alpha   = 0.059;                % Parámetro alfa de van Genuchten [1/cm]
C.soil.n       = 1.48;                 % Parámetro n de van Genuchten [-]
C.soil.K_sat   = 31.44;                % Conductividad hidráulica saturada Ks [cm/día]
C.soil.l       = 0.5;                  % Parámetro l de Mualem (típicamente 0.5)

% --- OTROS PARÁMETROS FÍSICOS ---
C.soil.Bulk_d  = 1.5;    % Densidad aparente [g/cm3]
C.soil.DisperL = 10.0;   % Dispersividad longitudinal [cm]

% Dinámica de drenaje Raes
C.soil.tau = 1.0;  % [mm/día] Parámetro de drenaje de Raes
% --- BLOCK C: TIME INFORMATION ------------------------------------------
% Estos valores están tomados del SELECTOR.IN de referencia (simulación de 1 día con paso ~1 h)
C.time.dt_days      = 0.00694;          % Paso de tiempo inicial [d] (≈1 h)
C.time.dtMin_days   = 0.00001;          % Paso de tiempo mínimo [d]
C.time.dtMax_days   = 0.125;          % Paso de tiempo máximo [d]
C.time.DMul         = 1.3;             % Factor de aumento del paso de tiempo (DMul)
C.time.DMul2        = 0.7;             % Factor de reducción del paso de tiempo (DMul2)
C.time.ItMin        = 3;               % Número mínimo de iteraciones antes de aumentar dt
C.time.ItMax        = 7;               % Número máximo de iteraciones antes de reducir dt
C.time.MPL          = 24;               % Número de puntos de impresión de tiempo (MPL)

C.time.tInit_days   = 0.0;             % Tiempo inicial de la simulación [d]
C.time.tMax_days    = 1.0;             % Tiempo final de la simulación [d] (1 día en el proyecto base)

C.time.lPrintD      = false;           % Imprimir a intervalos regulares (f) o tiempos específicos (t)
C.time.nPrintSteps  = 1;               % Número de pasos de impresión (si lPrintD = f)
C.time.tPrintInterval = 1.0;           % Intervalo de impresión en días (si lPrintD = t)
C.time.TPrint_days  = (1:24) / 24;             % Tiempo de impresión (cuando MPL=1) [d]

%% Parámetros de Feddes (root water uptake) según SELECTOR.IN de referencia
% NOTA: estos parámetros podrían vincularse a cada cultivo en el futuro.
C.selector_in.Feddes.P0   = -10;       % P0 [cm]: sin anoxia hasta esta presión
C.selector_in.Feddes.POpt = -25;       % POpt [cm]: presión óptima de extracción (en el SELECTOR base es -25 cm)
C.selector_in.Feddes.P2H  = -400;      % P2H [cm]: límite seco para alta demanda
C.selector_in.Feddes.P2L  = -600;      % P2L [cm]: límite seco para baja demanda
C.selector_in.Feddes.P3   = -5000;     % P3 [cm]: marchitez permanente
C.selector_in.Feddes.r2H  = 0.5;       % r2H [cm/d]: tasa de ET alta por encima de este valor
C.selector_in.Feddes.r2L  = 0.1;       % r2L [cm/d]: tasa de ET baja por debajo de este valor

%% Archivo PROFILE.DAT
% Valores iniciales del perfil (se pueden sobrescribir leyendo salidas de una simulación anterior)
C.profile_dat.Conc_n = [30 0.0 0.0];  % Concentraciones iniciales EN TODO EL PERFIL DEL SUELO de [NH4, NO2, NO3] en la capa superior


%% Configuración de profundidades para gráficos
C.plots.z_theta_cm = [-5, -10, -15, -20, -25];     % Profundidades para gráfico θ(t) y h(t) [cm]
C.plots.z_solute_cm = [-5, -10, -15,-20, -25];    % Profundidades para gráfico concentraciones [cm]
%% Archivo ATMOSPH.IN
% En el proyecto de referencia:
% MaxAL = 1, DailyVar = t, hCritS = 0, tAtm = 1, Prec = 0, rSoil = 0, rRoot = 0, hCritA = 0, tTop = 10, tBot = 0, Ampl = 0.1, cTop = 0, cBot = 1, RootDepth = 0
C.atmosph_in.MaxAL        = 1;         % Número máximo de registros de datos atmosféricos (MaxAL)
C.atmosph_in.DailyVar     = true;      % Usar variación diaria (DailyVar = t)
C.atmosph_in.hCritS_cm    = 2;         % hCritS [cm]: presión máxima permitida en la superficie (0 = sin límite de encharcamiento)
C.atmosph_in.hCritA_cm    = 50000;         %hCritA [cm]: límite de succión atmosférica
%se modifica más abajo

% Parámetros de temperatura/atmósfera en la superficie
C.atmosph_in.tTop_degC    = 10;        % Temperatura del suelo a nivel superficial [°C] (tTop, en el ATMOSPH.IN base)
C.atmosph_in.tBot_degC    = 0;         % Temperatura en el límite inferior [°C] (tBot)
C.atmosph_in.Ampl_degC    = 0.1;       % Amplitud de variación de temperatura en superficie [°C] (Ampl)

% Parámetros climáticos medios diarios (útiles cuando se genera ATMOSPH.IN desde ETc FAO)
C.atmosph_in.TMax_degC    = 30;        % Temperatura diaria máxima [°C] (placeholder, se sobrescribirá desde datos climáticos)
C.atmosph_in.TMin_degC    = 15;        % Temperatura diaria mínima [°C]
C.atmosph_in.RHMean_pct   = 70;        % Humedad relativa media diaria [%]

% Flujos superficiales (valores por defecto; normalmente se rellenan desde FAO-56 o METEO)
C.atmosph_in.irrigacion_mm   = 0;      % Lámina efectiva de riego [mm/d] (se reparte según esquema horario o diario)
C.atmosph_in.rain_mm         = 0;      % Precipitación efectiva [mm/d]
C.atmosph_in.evaporation_mm  = 0;      % Evaporación potencial (K_r*K_e*ET0) [mm/d]
C.atmosph_in.transpiration_mm = 0;     % Transpiración potencial (K_s*K_cb*ET0) [mm/d]

%% Creo que esto podemos sustituirlo por la tabla (ERID) 
% % Eventos de riego manual (solo en modo controlador = "manual")
% if strcmp(controlador, "manual")
%     C.atmosph_in.irrigation_events = [ ...
%         struct('day',  5, 'amount_mm', 40.0, 'duration_hours', 6, 'start_hour', 3, ...
%                ' integrado1', 0.7, 'cTop2', 0.7, 'cTop3', 0.7), ...   % Evento 1 de riego
%         struct('day', 12, 'amount_mm', 16.0, 'duration_hours', 4, 'start_hour', 7, ...
%                'cTop1', 0.7, 'cTop2', 0.1, 'cTop3', 0.2), ...   % Evento 2 de riego
%         struct('day', 22, 'amount_mm', 25.0, 'duration_hours', 8, 'start_hour', 10, ...
%                'cTop1', 0.7, 'cTop2', 0.1, 'cTop3', 0.2) ...    % Evento 3 de riego
%     ];
% end

%% Configuración de sistema de riego
C.riego.caudal_gotero_lts = 2.0;    % Caudal del gotero [L/h]
C.riego.area_planta_m2 = 0.5;       % Área por planta (marco de plantación) [m²]
C.riego.hora_inicio = 8;             % Hora de inicio de riego [0-23]

%% Archivo METEO.IN (parámetros generales; los valores diarios vendrán de los datos climáticos)
C.meteo.latitude_deg  = 37.38;         % Latitud [°] (del METEO.IN de referencia)
C.meteo.altitude_m    = 11;            % Altitud [m]
C.meteo.RadiationFlag = 1;             % Tipo de radiación (1: se da radiación de onda corta)
C.meteo.use_Penman_Hargreaves = false; % Si es true, HYDRUS usa Penman-Hargreaves; aquí está desactivado en el METEO.IN base

% Coeficientes de radiación (del METEO.IN base)
C.meteo.ShortWaveRadA = 0.25;          % Coeficiente A para radiación de onda corta
C.meteo.ShortWaveRadB = 0.5;           % Coeficiente B para radiación de onda corta
C.meteo.LongWaveRadA  = 0.9;           % Coeficiente A para radiación de onda larga
C.meteo.LongWaveRadB  = 0.1;           % Coeficiente B para radiación de onda larga

% Alturas de medida de viento y temperatura (coherentes con METEO.IN)
C.meteo.WindHeight_cm = 200;           % Altura de medida del viento [cm]
C.meteo.TempHeight_cm = 200;           % Altura de medida de la temperatura [cm]

%% Carga de parámetros de cultivo (NO MODIFICAR)
C = cultivo(C, C.cultivo.nombre, C.cultivo.mes_siembra );       % Carga parámetros específicos del cultivo
C.fao.theta_wp = C.soil.theta_r;
%C.fao.theta_fc = hydrus.calc_field_capacity_vg(C.soil.theta_r, C.soil.theta_s, C.soil.alpha, C.soil.n, -330);
[C.fao.theta_fc, C.fao.h_fc] = hydrus.calc_field_capacity_twarakavi(C.soil.theta_r, C.soil.theta_s, C.soil.alpha, C.soil.n, C.soil.K_sat);
C.fao.theta_wp = hydrus.calc_wilting_point_vg(C.soil.theta_r, C.soil.theta_s, C.soil.alpha, C.soil.n, C.selector_in.Feddes.P3);
E = fao.evap_layer_params(C.fao.theta_fc, C.fao.theta_wp, C.fao.Ze_m, "table");
% revisar esto después
%C.atmosph_in.hCritA_cm = abs(hydrus.vg_theta_to_h(max((C.fao.theta_wp)/2,C.soil.theta_r), C.soil.theta_r, C.soil.theta_s, C.soil.alpha, C.soil.n));

C.fao.REW_mm = E.REW_mm;       % AFE (Agotamiento fácilmente evaporable)
C.fao.TEW_mm = E.TEW_mm;       % AET (Agotamiento total evaporable)
if C.fao.theta_fc < C.fao.theta_wp
    warning('theta_fc < theta_wp. Revisa h_theta_* en cultivo (FC≈33 kPa; WP≈1500 kPa).');
end

%% Parámetros de transporte de solutos (SELECTOR.IN - BLOCK F)
C.selector_in.lChem = true;    
C.selector_in.NS    = 3;       % Número de solutos

% Inicializar estructura de solutos (Array de structs)
C.solutes = struct();

% --- SOLUTO 1: AMONIO (NH4+) ---
C.solutes(1).Name    = 'NH4';
C.solutes(1).DifW    = 1.64;   % Difusión en agua [cm2/d]
C.solutes(1).DifG    = 0.0;    % Difusión en gas
C.solutes(1).Ks      = 0.0;    % Ks (adsorción) - Típicamente lineal Kd
C.solutes(1).Nu      = 0.0;    % Nu
C.solutes(1).Beta    = 1.0;    % Beta
C.solutes(1).Henry   = 0.0;    % Henry
C.solutes(1).SnkL1   = 0.1;   % Degradación en fase líquida (SinkWater1)
C.solutes(1).SnkS1   = 0.0;    % Degradación en fase sólida (SinkSolid1)
C.solutes(1).SnkG1   = 0.0;    % Degradación en fase gas
C.solutes(1).SnkL1p  = 0.05;   % Producción/Transformación (SinkWater1') -> Paso a NO2
C.solutes(1).SnkS1p  = 0.0;    
C.solutes(1).SnkG1p  = 0.0;
C.solutes(1).SnkL0   = 0.0;    % Yield (Zero-order)
C.solutes(1).SnkS0   = 0.0;
C.solutes(1).SnkG0   = 0.0;
C.solutes(1).Alfa    = 0.0;

% --- SOLUTO 2: NITRITO (NO2-) ---
C.solutes(2).Name    = 'NO2';
C.solutes(2).DifW    = 1.47;   % Difusión distinta para NO2
C.solutes(2).DifG    = 0.0;
C.solutes(2).Ks      = 0.0;
C.solutes(2).Nu      = 0.0;
C.solutes(2).Beta    = 1.0;
C.solutes(2).Henry   = 0.0;
C.solutes(2).SnkL1   = 0.02;    % Desaparición NO2
C.solutes(2).SnkS1   = 0.0;
C.solutes(2).SnkG1   = 0.0;
C.solutes(2).SnkL1p  = 0.5;    % Transformación a NO3
C.solutes(2).SnkS1p  = 0.0;
C.solutes(2).SnkG1p  = 0.0;
C.solutes(2).SnkL0   = 0.0;
C.solutes(2).SnkS0   = 0.0;
C.solutes(2).SnkG0   = 0.0;
C.solutes(2).Alfa    = 0.0;

% --- SOLUTO 3: NITRATO (NO3-) ---
C.solutes(3).Name    = 'NO3';
C.solutes(3).DifW    = 1.64;
C.solutes(3).DifG    = 0.0;
C.solutes(3).Ks      = 0.0;
C.solutes(3).Nu      = 0.0;
C.solutes(3).Beta    = 1.0;
C.solutes(3).Henry   = 0.0;
C.solutes(3).SnkL1   = 0.0;    % El nitrato ya no se nitrifica más (a menos que haya desnitrificación)
C.solutes(3).SnkS1   = 0.0;
C.solutes(3).SnkG1   = 0.0;
C.solutes(3).SnkL1p  = 0.0;
C.solutes(3).SnkS1p  = 0.0;
C.solutes(3).SnkG1p  = 0.0;
C.solutes(3).SnkL0   = 0.0;
C.solutes(3).SnkS0   = 0.0;
C.solutes(3).SnkG0   = 0.0;
C.solutes(3).Alfa    = 0.0;

% SOLUTO 1: AMONIO (NH4+)
C.atmosph_in.solute1 = struct();
C.atmosph_in.solute1.Name    = 'NH4';   % Nombre del soluto 1
C.atmosph_in.solute1.Bulk_d  = 1.5;    % Densidad aparente [g/cm³]
C.atmosph_in.solute1.DisperL = 10.0;   % Dispersividad longitudinal [cm] (coherente con SELECTOR.IN base)
C.atmosph_in.solute1.Difus_W = 1.64;    % Coef. difusión molecular en agua [cm²/día] (puede ajustarse)
C.atmosph_in.solute1.Difus_G = 0.0;    % Coef. difusión molecular en fase gaseosa [cm²/día]
C.atmosph_in.solute1.SnkL1   = 0.05;   % Tasa de degradación del Amonio (cantidad de Amonio que desaparece).
C.atmosph_in.solute1.SnkL1_prima   = 0.05;   % Tasa de Amonio que se convierte a Nitrito (mu')

% SOLUTO 2: NITRITO (NO2-)
C.atmosph_in.solute2 = struct();
C.atmosph_in.solute2.Name    = 'NO2';  % Nombre del soluto 2
C.atmosph_in.solute2.Bulk_d  = 1.5;    % Densidad aparente [g/cm³]
C.atmosph_in.solute2.DisperL = 10.0;   % Dispersividad longitudinal [cm]
C.atmosph_in.solute2.Difus_W = 1.47;    % Coef. difusión molecular en agua [cm²/día]
C.atmosph_in.solute2.Difus_G = 0.0;    % Coef. difusión molecular en fase gaseosa [cm²/día]
C.atmosph_in.solute2.SnkL1   = 0.5;   % Tasa de degradación del Amonio (cantidad de Nitrito que desaparece).
C.atmosph_in.solute2.SnkL1_prima   = 0.5;   % Tasa de Nitrito que se convierte a Nitrato (mu')

% SOLUTO 3: NITRATO (NO3-)
C.atmosph_in.solute3 = struct();
C.atmosph_in.solute3.Ks    = 0;        % Adsorption isotherm coefficient, ks, for material type M [L3M-1]. Set equal to zero if no adsorption is to be considered.
C.atmosph_in.solute3.Name    = 'NO3';  % Nombre del soluto 3
C.atmosph_in.solute3.Bulk_d  = 1.5;    % Densidad aparente [g/cm³]
C.atmosph_in.solute3.DisperL = 10.0;   % Dispersividad longitudinal [cm]
C.atmosph_in.solute3.Difus_W = 1.64;    % Coef. difusión molecular en agua [cm²/día]
C.atmosph_in.solute3.Difus_G = 0.0;    % Coef. difusión molecular en fase gaseosa [cm²/día]
C.atmosph_in.solute2.SnkL1   = 0.0;   % Tasa de degradación del Amonio (cantidad de Nitrito que desaparece).
C.atmosph_in.solute2.SnkL1_prima   = 0.0;   % Tasa de Nitrato que se convierte a ... (mu')

% %% Creo que esto podemos sustituirlo por la tabla (ERID). Concentraciones de nutrientes en agua de riego
% C.nutrientes.cTop_NH4 = 0.0;  % Concentración de NH4 en riego [mol/L]
% C.nutrientes.cTop_NO2 = 0.0;  % Concentración de NO2 en riego [mol/L]
% C.nutrientes.cTop_NO3 = 0.0;  % Concentración de NO3 en riego [mol/L]
C.nutrientes.cBot_NH4 = 0.0;  % Concentración de NH4 en fondo (BC inferior) [mol/L]
C.nutrientes.cBot_NO2 = 0.0;  % Concentración de NO2 en fondo [mol/L]
C.nutrientes.cBot_NO3 = 0.0;  % Concentración de NO3 en fondo [mol/L]

%% [PAQUI] CALENDARIO INTEGRADO DE RIEGO Y ABONADO
%% Formato: [ Día, Hora, Agua(mm), Conc_NH4, Conc_NO2, Conc_NO3 ]
% =========================================================================
C.nutrientes.tabla_control = [ ...
    % 1,  08,  10,   0.0,   0.0,   0 ;  % Día 4, 8:00 AM, 15mm de agua + abono
    5,  08,  30,   0.0,   0.0,   0 ;  % Día 8, 10:00 AM, 10mm de agua + abono
   % 40,  08,  30,   0.0,   0.0,   0 ;  % Día 12, 16:00 PM, 20mm, solo Nitrato
];
%% =========================================================================
%% --- Guardado a .mat  -----------------------
outFile = 'configuraciones.mat';        % Nombre del archivo .mat donde se guarda la configuración
save(outFile, 'C');
fprintf('Configuración guardada en: %s\n', outFile);
end