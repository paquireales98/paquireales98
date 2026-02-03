%% ================================================================
%  MAIN_DAILY_LOOP — Simulador día a día (FAO-56 + HYDRUS)
%  ================================================================
%  
%  Este script ejecuta HYDRUS-1D de forma iterativa, día por día:
%    1. Día k: ejecuta HYDRUS con clima y condiciones del día
%    2. Lee salidas finales (θ, h, concentraciones)
%    3. Las usa como condiciones iniciales del día k+1
%    4. Repite hasta completar todo el ciclo del cultivo
%
%  Versión: 3.0 (con datos horarios para ATMOSPH.IN)
%  ================================================================

clear; clc; close all;

fprintf('\n========================================\n');
fprintf('SIMULADOR DE RIEGO - BUCLE DIARIO\n');
fprintf('FAO-56 + HYDRUS (día a día)\n');
fprintf('VERSIÓN 3.0 - Datos horarios\n');
fprintf('========================================\n\n');

%% [1] Configuración global
fprintf('[1] Configurando simulación...\n');

conf = cfg.config("sevilla", "lechuga", 4, "manual");
conf.paths.root_dir = 'C:\sim_riego\sim_riego'; 

% Crear ID único y estructura de carpetas
run_id = datestr(now, 'yyyymmdd_HHMMSS');
run_dir = fullfile(conf.paths.root_dir, "results", run_id);

% Crear carpetas
if ~exist(run_dir, 'dir')
    mkdir(run_dir);
end
mkdir(fullfile(run_dir, 'config_used'));
mkdir(fullfile(run_dir, 'hydrus_work'));
mkdir(fullfile(run_dir, 'plots'));
mkdir(fullfile(run_dir, 'daily_outputs'));  % Para guardar outputs día a día

fprintf('   ✓ ID: %s\n', run_id);
fprintf('   ✓ Carpeta: %s\n', run_dir);

%% [2] Clima recortado al ciclo del cultivo
fprintf('\n[2] Cargando datos climáticos...\n');

cl = clima.load_timeseries(conf);

% Número de días del ciclo
n_days = height(cl.daily);
n_days = 10;

fprintf('   ✓ Periodo: %s → %s\n', ...
    datestr(cl.daily.Time(1)), datestr(cl.daily.Time(end)));
fprintf('   ✓ Duración: %d días\n', n_days);
fprintf('   ✓ Datos horarios: %d horas (%d días × 24)\n', ...
    height(cl.hourly), n_days);

%% [3] θ_FC y θ_WP con van Genuchten
fprintf('\n[3] Calculando parámetros hidráulicos...\n');

fprintf('   θ_FC = %.3f | θ_WP = %.3f\n', conf.fao.theta_fc, conf.fao.theta_wp);

% REW/TEW con Ze de config
Eev = fao.evap_layer_params(conf.fao.theta_fc, conf.fao.theta_wp, conf.fao.Ze_m, "table");
conf.fao.REW_mm = Eev.REW_mm;
conf.fao.TEW_mm = Eev.TEW_mm;

fprintf('   REW = %.2f mm | TEW = %.2f mm\n', conf.fao.REW_mm, conf.fao.TEW_mm);

%% [4] Zr(t) [cm] y diario
fprintf('\n[4] Calculando profundidad de raíces...\n');

[Zr_cm, Zr_day_cm] = fao.root_depth(conf, cl.t);
Zr_m = Zr_cm / 100;

fprintf('   Zr inicial = %.1f cm\n', Zr_cm(1));
fprintf('   Zr máximo  = %.1f cm\n', max(Zr_cm));

%% [5] Kcb(t) y Kcmax
fprintf('\n[5] Calculando coeficientes de cultivo...\n');

[Kcb_step, Kcb_tab_day, Kcb_day, Kcmax_day, h_day, metaK] = fao.kcb_curve(conf, cl);

fprintf('   Kcb_tab (medio) = %.2f\n', mean(Kcb_tab_day, 'omitnan'));
fprintf('   Kcb_adj (medio) = %.2f\n', mean(Kcb_day, 'omitnan'));
fprintf('   Kcmax   (medio) = %.2f\n', mean(Kcmax_day, 'omitnan'));

[fc_vec, Kcb_min] = fao.calc_fc(Kcb_day, Kcmax_day, h_day, 'dry');

%% [6] Copiar template HYDRUS inicial
fprintf('\n[6] Copiando template HYDRUS...\n');

template_dir = fullfile(conf.paths.root_dir, conf.paths.ref_rel);
hydrus_work = fullfile(run_dir, 'hydrus_work');

% Copiar archivos estáticos (SELECTOR.IN, HYDRUS1D.DAT, METEO.IN)
copyfile(fullfile(template_dir, 'HYDRUS1D.DAT'), hydrus_work);
if exist(fullfile(template_dir, 'METEO.IN'), 'file')
    copyfile(fullfile(template_dir, 'METEO.IN'), hydrus_work);
end

% SELECTOR.IN se escribe desde config
hydrus.write_SELECTOR_IN(conf, fullfile(hydrus_work, 'SELECTOR.IN'));
fprintf('   ✓ Template copiado\n');

%% [7] Estructura de resultados
fprintf('\n[7] Inicializando estructura de resultados...\n');

results = struct();
results.run_id = run_id;
results.conf = conf;
results.start_date = cl.daily.Time(1);
results.end_date = cl.daily.Time(end);
results.n_days = n_days;
results.daily = struct([]);  % Se llenará día a día

%%Resultados para modelo de la FAO_56
%% Inicializar estructura de resultados FAO-56 (para comparación)
results_FAO = struct();
results_FAO.R_mm = zeros(n_days, 24);           % Reserva horaria [mm]
results_FAO.De_mm = zeros(n_days, 24);          % Agotamiento capa evap [mm]
results_FAO.T_actual_h = zeros(n_days, 24);    % Transpiración real [mm/h]
results_FAO.E_actual_h = zeros(n_days, 24);    % Evaporación real [mm/h]
results_FAO.DP.actual = zeros(n_days,24);      %drenaje profundo [mm/h]
results_FAO.ETc_h = zeros(n_days, 24);         % ETc real [mm/h]
results_FAO.R_daily = zeros(n_days, 1);        % Reserva final diaria [mm]
results_FAO.De_daily = zeros(n_days, 1);       % De final diaria [mm]
results_FAO.Conc_NH4_daily = zeros(n_days, 1);
results_FAO.Conc_NO2_daily = zeros(n_days, 1);
results_FAO.Conc_NO3_daily = zeros(n_days, 1);
results_FAO.Conc_Hydrus_Avg = zeros(n_days, 24, 3);

%Inicializar estados para reserva hídrica (suponemos que empieza en
%capacidad de campo)
W_Res_prev = 1000*(conf.fao.theta_fc-conf.fao.theta_wp)*conf.cultivo.Zr_min;
W_Res_SL_prev = 1000*(conf.fao.theta_fc-0.5*conf.fao.theta_wp)*conf.fao.Ze_m;
%% ========================================================================
%  [8] BUCLE DIARIO PRINCIPAL
%  ========================================================================
fprintf('\n========================================\n');
fprintf('[8] INICIANDO BUCLE DIARIO (%d días)\n', n_days);
fprintf('========================================\n\n');

% Variables de estado FAO-56 (se actualizan día a día)
Dr_prev_mm = 0.0;  % Agotamiento zona radicular inicial [mm]
De_prev_mm = 0.0;  % Agotamiento capa superficial inicial [mm]

% Condiciones iniciales HYDRUS (solo para día 1)
theta_init = [];
conc_init = [];

% Inicialización de vector para guardar p corregidos
p_real_series = conf.fao.p_base*ones(n_days,1);

% Bandera de éxito global
simulation_ok = true;

% Cálculo de contenido volumétrico para RAW real
theta_P2H = fao.vg_theta_at(abs(conf.selector_in.Feddes.P2H),'cm',conf.soil);
theta_mean_series = conf.fao.theta_fc*ones(n_days,1);

%Ie_mm_daily = [0 0 4 4 4 0 0 0...]; %se puede definir una matriz para riego
%diario de n_days elementos % Paqui


% --- INICIALIZACIÓN DE NUTRIENTES Y RESERVA ---

nutrient_conc_h = [30, 0.0, 0.0]; % Amonio, Nitrito, Nitrato (mg/L) en el suelo previo al dia 1 de la simulacion

% Preparamos las "estanterías" para guardar 24 datos por cada día
results_FAO.Conc_NH4_hourly = zeros(n_days, 24);
results_FAO.Conc_NO2_hourly = zeros(n_days, 24);
results_FAO.Conc_NO3_hourly = zeros(n_days, 24);

% También guardaremos la reserva de agua horaria para comparar
results_FAO.W_Res_hourly = zeros(n_days, 24); 


for k = 1:n_days
    
    fprintf('\n----------------------------------------\n');
    fprintf('DÍA %d / %d — %s\n', k, n_days, datestr(cl.daily.Time(k)));
    fprintf('----------------------------------------\n');
    
    day_idx = k;
    
    %% (A) Parámetros del día k
    Kcb_k = Kcb_day(k);
    Kcmax_k = Kcmax_day(k);
    Zr_k_cm = Zr_day_cm(k);
    Zr_k_m = Zr_k_cm / 100;
    fc_k = fc_vec(k);
    fprintf('  Kcb = %.3f | Kcmax = %.3f | Zr = %.1f cm | fc = %.2f\n', ...
            Kcb_k, Kcmax_k, Zr_k_cm, fc_k);
    
    %% ====================================================================
    %  (B) Extraer clima del día k - DATOS DIARIOS Y HORARIOS
    %  ====================================================================
    
    % ET0 diario (para cálculos FAO-56)
    if ismember('ET0_mm', cl.daily.Properties.VariableNames)
        ET0_k = cl.daily.ET0_mm(k);
    else
        error('cl.daily no tiene columna ET0_mm');
    end
    
    % Precipitación diaria (para balance FAO-56)
    if ismember('Prec_mm', cl.daily.Properties.VariableNames)
        P_mm = cl.daily.Prec_mm(k);
    elseif isfield(cl, 'P')
        P_mm = cl.P(k);
    else
        P_mm = 0.0;
    end
    
    %P_mm = 0.0; %se puede descomentar esta línea para evitar lluvia (paqui)
    
    % ===== DATOS HORARIOS DEL DÍA K =====
    hora_ini = (k-1)*24 + 1;
    hora_fin = k*24;
    
    % ET0 horario [mm/h] - vector 24x1
    ET0_hourly = cl.hourly.ET0_mm(hora_ini:hora_fin);
    
    % Precipitación horaria [mm/h] - vector 24x1
    if ismember('Prec_mm', cl.hourly.Properties.VariableNames)
        Prec_hourly = cl.hourly.Prec_mm(hora_ini:hora_fin);
    else
        % Si no hay datos horarios, distribuir uniformemente
        Prec_hourly = ones(24,1) * P_mm / 24;
    end
    
    Pe_mm = P_mm;  % Precipitación efectiva (diaria, para balance FAO)
    
    %% ====================================================================
    %  (C) Calcular E_pot y T_pot HORARIOS
    %  ====================================================================
    fprintf('  Calculando ETc horaria...\n');
    
    % Calcular TAW y RAW del día (para decisión de riego)
    TAW_mm = 1000*(conf.fao.theta_fc - conf.fao.theta_wp) * Zr_k_m;
    
    % Llamar a calc_potential_etc CON ET0_hourly
    [T_pot_h, E_pot_h, out] = fao.calc_potential_etc(...
        conf, ET0_k, ET0_hourly, Kcb_k, Kcmax_k, Zr_k_m, fc_k);
    
    % Extraer totales diarios (para balance FAO y decisión de riego)
    T_pot_mm = out.T_pot_diario_mm;
    E_pot_mm = out.E_pot_diario_mm;
    
    % Ajustar p según ET diaria
    p_k = conf.fao.p_base + 0.04*(5-(T_pot_mm + E_pot_mm));
    p_k = max(0.1, min(0.8, p_k));
    p_real_series(k) = p_k;
    
    % RAW ajustado
    RAW_mm = 1000*(conf.fao.theta_fc - theta_P2H) * Zr_k_m;

    
    % =====================================================================
    % %% [PAQUI] MODO DIAGNÓSTICO: AISLAMIENTO QUÍMICO
    % Activamos esto para que no haya movimiento de agua, solo nitrificación.
    % Comenta estas líneas para volver a la simulación normal.
    % =====================================================================
    % 1. Anulamos entradas diarias
    P_mm = 0.0;     % Sin lluvia
    % Ie_mm = 0.0;    % Sin riego
    ET0_k = 0.0;    % Sin demanda evaporativa

    % 2. Anulamos vectores horarios (lo que va a HYDRUS y al balance FAO)
    ET0_hourly = zeros(24,1);
    Prec_hourly = zeros(24,1);
    % riego_hourly = zeros(24,1);
    
    % 3. Forzamos que la transpiración y evaporación potencial sean cero
    T_pot_h = zeros(24,1);
    E_pot_h = zeros(24,1);
    
    % 4. Aseguramos que los totales en la estructura 'out' sean cero
    out.T_pot_diario_mm = 0;
    out.E_pot_diario_mm = 0;
    % ===================================================================== 

    %% ====================================================================
    %  (D) Controlador de riego - DISTRIBUCIÓN REALISTA (Caudal Nominal)
    %  ====================================================================
    
    %% 1. DECISIÓN DE RIEGO (basada en balance diario FAO)

    %% --- [OPCIÓN A] RIEGO AUTOMÁTICO (ERID) ---
    % if Dr_prev_mm > RAW_mm
    %     Ie_mm = Dr_prev_mm; % Reponer lo agotado
    % else
    %     Ie_mm = 0.0;
    % end
    % % hora_inicio_prog = conf.riego.hora_inicio; 
    % % fila_idx = [];
    % %Ie_mm = Ie_mm_dayli(k); %se puede descomentar esta línea si se define riegos fijos  


    %% --- [OPCIÓN B] RIEGO MANUAL (TABLA PAQUI) ---
    tabla = conf.nutrientes.tabla_control;
    fila_idx = find(tabla(:, 1) == k); 
    if ~isempty(fila_idx)
        Ie_mm = tabla(fila_idx, 3);                
        hora_inicio_prog = tabla(fila_idx, 2);      
    else
        Ie_mm = 0.0;
        hora_inicio_prog = conf.riego.hora_inicio;
    end
    
    % 2. Configuración del sistema
    if ~isfield(conf, 'riego')
        conf.riego = struct();
    end

    caudal_lts = conf.riego.caudal_gotero_lts; 
    area_m2    = conf.riego.area_planta_m2;
    
    % Intensidad nominal del sistema [mm/h] (Velocidad máxima de llenado)
    intensidad_nominal = caudal_lts / area_m2; 
    
    % 3. Inicializar vector de riego horario (todo a cero)
    riego_hourly = zeros(24, 1);
    
    % Variables para control de tiempo
    hora_inicio_idx = hora_inicio_prog + 1; % +1 porque Matlab es base-1 (Hora 0 es índice 1)
    horas_totales_riego = 0; % Contador para estadísticas
    
    if Ie_mm > 0
        % Cálculo de horas completas y remanente
        % Ejemplo: 11 mm / 4 mm/h -> 2 horas full y sobran 3 mm
        n_horas_full = floor(Ie_mm / intensidad_nominal);
        remanente_mm = mod(Ie_mm, intensidad_nominal);
        
        % Llenar horas completas a máxima capacidad
        current_idx = hora_inicio_idx;
        for h = 1:n_horas_full
            if current_idx <= 24
                riego_hourly(current_idx) = intensidad_nominal;
                current_idx = current_idx + 1;
            end
        end
        
        % Llenar la última hora con el remanente (si cabe en el día)
        if remanente_mm > 1e-4 && current_idx <= 24
            riego_hourly(current_idx) = remanente_mm;
            % current_idx se incrementa al final para calcular la duración total
            horas_totales_riego = n_horas_full + 1; 
        else
            horas_totales_riego = n_horas_full;
        end
        
        % Calcular hora fin para logs
        hora_fin_real = hora_inicio_prog + horas_totales_riego; + horas_totales_riego;
        
        fprintf('  → RIEGO: %.2f mm (Capacidad: %.1f mm/h)\n', Ie_mm, intensidad_nominal);
        fprintf('           Distribución: %d horas a %.1f mm + 1 hora a %.1f mm\n', ...
                n_horas_full, intensidad_nominal, remanente_mm);
    else
        fprintf('  → Sin riego\n');
        hora_fin_real = hora_inicio_prog;
    end

    % Guardar duración estimada (entera) para metadatos
    duracion_riego = ceil(Ie_mm / intensidad_nominal);
    conf.riego.duracion_horas = duracion_riego;

    %% ====================================================================
    %  (E) Preparar CONCENTRACIONES HORARIAS
    %  =========================d===========================================
    % Las concentraciones se aplican SOLO durante el riego
    % (en la precipitación no hay nutrientes)
   
    
    % Vectores de concentración horaria [mg/L] - 24x1 (para cada soluto)
    cTop1_hourly = zeros(24, 1);  % NH4
    cTop2_hourly = zeros(24, 1);  % NO2
    cTop3_hourly = zeros(24, 1);  % NO3

    % % --- [OPCIÓN A] RIEGO AUTOMÁTICO (ERID) ---
    % % Aplicar concentraciones SOLO en horas de riego
    % if Ie_mm > 0
    %     idx_riego = (riego_hourly > 0);  % Máscara booleana
    %     cTop1_hourly(idx_riego) = conf.nutrientes.cTop_NH4;
    %     cTop2_hourly(idx_riego) = conf.nutrientes.cTop_NO2;
    %     cTop3_hourly(idx_riego) = conf.nutrientes.cTop_NO3;
    % end

   % --- [OPCIÓN B] RIEGO MANUAL (TABLA PAQUI) ---
    % 1. Primero, "creamos" las variables para que el programa no de error
    if ~isempty(fila_idx)
        % Si el día está en la tabla, tomamos sus valores
        conf.nutrientes.cTop_NH4 = tabla(fila_idx, 4); 
        conf.nutrientes.cTop_NO2 = tabla(fila_idx, 5);
        conf.nutrientes.cTop_NO3 = tabla(fila_idx, 6);
    else
        % Si el día NO está en la tabla, les damos valor 0.0
        conf.nutrientes.cTop_NH4 = 0.0;
        conf.nutrientes.cTop_NO2 = 0.0;
        conf.nutrientes.cTop_NO3 = 0.0;
    end

    % 2. Ahora, si hay riego, llenamos el reparto horario
    if Ie_mm > 0
        idx_riego = (riego_hourly > 0); 
        cTop1_hourly(idx_riego) = conf.nutrientes.cTop_NH4;
        cTop2_hourly(idx_riego) = conf.nutrientes.cTop_NO2;
        cTop3_hourly(idx_riego) = conf.nutrientes.cTop_NO3;
        
    end
    
    % Concentraciones en el fondo (boundary condition inferior)
    cBot1 = conf.nutrientes.cBot_NH4;
    cBot2 = conf.nutrientes.cBot_NO2;
    cBot3 = conf.nutrientes.cBot_NO3;
    
    %% ====================================================================
    %  (F) Preparar struct para ATMOSPH.IN - VERSIÓN HORARIA
    %  ====================================================================
    daily_fao = struct();
    
    % === VALORES DIARIOS (para referencia/logging) ===
    daily_fao.ET0_mm      = ET0_k;
    daily_fao.P_mm        = P_mm;
    daily_fao.Ie_mm       = Ie_mm;
    daily_fao.Kcb         = Kcb_k;
    daily_fao.Kcmax       = Kcmax_k;
    daily_fao.T_pot_mm    = T_pot_mm;
    daily_fao.E_pot_mm    = E_pot_mm;
    daily_fao.Dr_prev_mm  = Dr_prev_mm;
    daily_fao.De_prev_mm  = De_prev_mm;
    daily_fao.Zr_k_cm     = Zr_k_cm;
    daily_fao.Zr_k_m      = Zr_k_m;
    
    % === VECTORES HORARIOS (24 elementos cada uno) ===
    daily_fao.ET0_hourly        = ET0_hourly;       % [mm/h] 24x1
    daily_fao.Prec_hourly       = Prec_hourly;      % [mm/h] 24x1
    daily_fao.riego_hourly      = riego_hourly;     % [mm/h] 24x1
    daily_fao.T_pot_hourly      = T_pot_h;          % [mm/h] 24x1
    daily_fao.E_pot_hourly      = E_pot_h;          % [mm/h] 24x1
    daily_fao.cTop1_hourly      = cTop1_hourly;     % [mg/L] 24x1 (NH4)
    daily_fao.cTop2_hourly      = cTop2_hourly;     % [mg/L] 24x1 (NO2)
    daily_fao.cTop3_hourly      = cTop3_hourly;     % [mg/L] 24x1 (NO3)
    
    % === CONCENTRACIONES EN EL FONDO (escalares) ===
    daily_fao.cBot1 = cBot1;
    daily_fao.cBot2 = cBot2;
    daily_fao.cBot3 = cBot3;
    
    % === CONFIGURACIÓN DE RIEGO ===
    daily_fao.hora_inicio_riego = conf.riego.hora_inicio;
    daily_fao.duracion_riego    = duracion_riego;
    
    %% ====================================================================
    %  (G) Escribir archivos HYDRUS para el día k
    %  ====================================================================
    fprintf('  Escribiendo archivos HYDRUS...\n');
    
    % ATMOSPH.IN - AHORA CON DATOS HORARIOS
    atmosph_path = fullfile(hydrus_work, 'ATMOSPH.IN');
    hydrus.write_ATMOSPH_IN(atmosph_path, daily_fao, conf);
    
    % PROFILE.DAT - Condiciones iniciales
    profile_path = fullfile(hydrus_work, 'PROFILE.DAT');
    if k == 1
        % Día 1: usar condiciones iniciales de config
        hydrus.write_PROFILE_DAT(conf, profile_path, [], []);
    else
        % Días k>1: usar salidas del día anterior
        hydrus.write_PROFILE_DAT(conf, profile_path, theta_init, conc_init);
    end
    
    %% (H) Escribir ROOTDIST.IN
    fprintf('  Escribiendo ROOTDIST.IN...\n');
    root_data.z_nodes = linspace(conf.perfil.z_top, conf.perfil.z_bottom, conf.perfil.n_nodes)';
    root_data.Zr = -Zr_k_cm;
    
    hydrus.write_ROOTDIST_IN(root_data, hydrus_work);

    %% ====================================================================
    %  (I) Ejecutar HYDRUS
    %  ====================================================================
    fprintf('  Ejecutando HYDRUS...\n');
    
    success = hydrus.run_hydrus(hydrus_work, conf);
    
    if ~success
        fprintf('  ✗ HYDRUS falló en día %d\n', k);
        simulation_ok = false;
        break;
    end
    pause(1)
    fprintf('  ✓ HYDRUS completado\n');
    
    %% ====================================================================
    %  (I) Leer resultados de HYDRUS
    %  ====================================================================
    fprintf('  Leyendo resultados...\n');
    prof = hydrus.read_Profile_out(fullfile(hydrus_work, 'Profile.out'));
    balance = hydrus.read_BALANCE_OUT(hydrus_work);
    % Leer perfiles finales para usar como condiciones iniciales del día k+1
    [theta_final, conc_final, h_final] = ...
    hydrus.prepare_next_day(hydrus_work);
    
    % Actualizar condiciones iniciales para próxima iteración
    theta_init = theta_final;
    conc_init = conc_final;
    % Leer z_profile_cm por separado
    nod_inf_file = fullfile(hydrus_work, 'Nod_Inf.out');
    if exist(nod_inf_file, 'file')
        nod = hydrus.read_Nod_Inf(nod_inf_file);
        z_profile_cm = nod.z;
    else
        z_profile_cm = [];
    end
    


    %% ====================================================================
    %  (K) Guardar resultados del día k
    %  ====================================================================
    results.daily(k).date = cl.daily.Time(k);
    results.daily(k).day_idx = k;
    results.daily(k).fao = daily_fao;
    results.daily(k).Ie_mm = Ie_mm;
    results.daily(k).Kcb = Kcb_k;
    results.daily(k).Kcmax = Kcmax_k;
    results.daily(k).Zr_cm = Zr_k_cm;
    results.daily(k).fc = fc_k;
    results.daily(k).theta_final = theta_final;
    results.daily(k).h_final = h_final;
    results.daily(k).z_profile_cm = z_profile_cm;
    
    % Guardar perfiles finales (cada día)
    if mod(k, 1) == 0 || k == n_days
        results.daily(day_idx).theta_final = theta_init;
        results.daily(day_idx).h_final = h_final;
        results.daily(day_idx).conc_final = conc_init;
    end

    % Balance de masa
    if ~isempty(balance.time)
        results.daily(day_idx).balance = balance;
    end

    % Copiar outputs (cada 1 día)
    if mod(k, 1) == 0 || k == n_days
        day_backup = fullfile(run_dir, 'daily_outputs', sprintf('day_%03d', k));
        mkdir(day_backup);
        copyfile(fullfile(hydrus_work, '*'), day_backup);
        fprintf('  ✓ Outputs guardados en daily_outputs/day_%03d\n', k);
    end

    %% (I-BIS) Leer Geometría y Calcular Sensores (Actualizado)
    nod_inf_file = fullfile(hydrus_work, 'Nod_Inf.out');
    
    if exist(nod_inf_file, 'file')
        nod = hydrus.read_Nod_Inf(nod_inf_file);
        z_profile_cm = nod.z; % Guardar geometría para results
        
        % FILTRADO HORARIO:
        % HYDRUS suele guardar t=0 (condición inicial) + 24 pasos.
        % Nos interesan los pasos 1 a 24 del día actual.
        if length(nod.t) > 24
            % Tomamos los últimos 24 registros (horas 1 a 24)
            idx_keep = (length(nod.t)-23):length(nod.t);
        else
            % Si hay menos o justo 24, tomamos todo
            idx_keep = 1:length(nod.t);
        end
        
        % Extraer matriz de humedad RECORTADA [Nodos x 24]
        theta_hourly_matrix = nod.theta(:, idx_keep);
        
        % --- CÁLCULO DE SENSORES VIRTUALES (HORARIO) ---
        sensors_day = hydrus.calc_virtual_sensors(conf, theta_hourly_matrix, nod.z);
        
        % Guardar en estructura diaria
        results.daily(k).sensors = sensors_day;
        
        % Log en consola (mostramos promedio del primer sensor como referencia)
        if ~isempty(sensors_day)
            mean_val = mean(sensors_day(1).values);
            fprintf('    [Sensor %s]: media diaria %.3f (Rango %.1f-%.1f cm)\n', ...
                sensors_day(1).ID, mean_val, ...
                conf.sensors(1).Depth_cm - conf.sensors(1).Range_cm/2, ...
                conf.sensors(1).Depth_cm + conf.sensors(1).Range_cm/2);
        end
    else
        z_profile_cm = [];
        results.daily(k).sensors = [];
    end

    %% (M) Actualizar agotamientos basados en HYDRUS (reserva de agua real)
    fprintf('  Calculando agotamientos desde perfil HYDRUS...\n');
    
    % Profundidades de los nodos [cm] (negativas hacia abajo)
    % Debe coincidir con PROFILE.DAT: 0 a -200 cm, 201 nodos
    if ~exist('z_nodes_cm', 'var')
        z_nodes_cm = linspace(0, -200, 201)';  % Definir una vez
    end
    
    % Convertir a positivo (profundidad absoluta) para cálculos
    z_abs_cm = -z_nodes_cm;  % [0, 1, 2.0, ..., 200]
    
    % Contenido volumétrico de agua al final del día k
    theta_profile = theta_init;  % Ya leído de HYDRUS
    
    %% (M1) Actualizar Dr (zona radicular)
    % Profundidad de raíces del día k [cm]
    Zr_k_cm_actual = Zr_k_cm;
    
    % Índices de nodos dentro de la zona radicular
    idx_root = z_abs_cm <= Zr_k_cm_actual;
    
    if sum(idx_root) < 2
        warning('Zona radicular muy pequeña (Zr = %.1f cm), usando Dr del día anterior', Zr_k_cm_actual);
        Dr_next_mm = Dr_prev_mm;
    else
        % Integrar θ(z) en la zona radicular [mm de agua]
        % W = ∫[0 to Zr] θ(z) dz  (convertir cm → mm multiplicando por 10)
        z_root = z_abs_cm(idx_root);
        theta_root = theta_profile(idx_root);
        W_actual_mm = trapz(z_root, theta_root) * 10;  % cm³/cm² → mm
        theta_mean = mean(theta_root); %promedio de humdedad en zona radicular
        theta_mean_series(k) = theta_mean;
        % Agua a capacidad de campo en zona radicular [mm]
        W_FC_mm = conf.fao.theta_fc * Zr_k_cm_actual * 10;
        
        % Agua en punto marchitez [mm]
        W_WP_mm = conf.fao.theta_wp * Zr_k_cm_actual * 10;
        
        % TAW basado en HYDRUS
        TAW_hydrus_mm = W_FC_mm - W_WP_mm;
        
        % Agotamiento en zona radicular
        if W_actual_mm > W_FC_mm
            Dr_next_mm = 0;
        else
            % Agotamiento: Dr = W_FC - W_actual
            Dr_next_mm = W_FC_mm - W_actual_mm;
        end

        % RAW basado en hydrus
        W_RAW__mm = theta_P2H * Zr_k_cm_actual * 10;
        RAW_hydrus_mm = W_FC_mm - W_RAW__mm;
        % Limitar a [0, TAW]
        Dr_next_mm = max(0, min(Dr_next_mm, TAW_hydrus_mm));
        
        fprintf('    Zona radicular (Zr = %.1f cm):\n', Zr_k_cm_actual);
        fprintf('      W_FC    = %.2f mm\n', W_FC_mm);
        fprintf('      W_actual = %.2f mm\n', W_actual_mm);
        fprintf('      TAW     = %.2f mm\n', TAW_hydrus_mm);
        fprintf('      Dr      = %.2f mm\n',Dr_next_mm);
    end
    %% (M2) Actualizar De (capa superficial de evaporación)
    % Profundidad de la capa de evaporación [cm]
    Ze_cm = conf.fao.Ze_m * 100;
    
    % Índices de nodos en la capa superficial
    idx_evap = z_abs_cm <= Ze_cm;
    
    if sum(idx_evap) < 2
        warning('Capa de evaporación muy pequeña (Ze = %.1f cm), usando De del día anterior', Ze_cm);
        De_next_mm = De_prev_mm;
    else
        % Integrar θ(z) en la capa superficial [mm]
        z_evap = z_abs_cm(idx_evap);
        theta_evap = theta_profile(idx_evap);
        W_evap_actual_mm = trapz(z_evap, theta_evap) * 10;
        
        % Agua a capacidad de campo en capa superficial [mm]
        W_evap_FC_mm = conf.fao.theta_fc * Ze_cm * 10;
        
        % Agua en punto marchitez × 0.5 (según FAO-56 para evaporación)
        W_evap_min_mm = 0.5 * conf.fao.theta_wp * Ze_cm * 10;
        
        % TEW basado en HYDRUS
        TEW_hydrus_mm = W_evap_FC_mm - W_evap_min_mm;
        
        % Agotamiento en capa de evaporación
        if W_evap_actual_mm > W_evap_FC_mm
            De_next_mm = 0;
        else
            % Agotamiento: De = W_FC - W_actual
            De_next_mm = W_evap_FC_mm - W_evap_actual_mm;
        end
        
        % Limitar a [0, TEW]
        De_next_mm = max(0, min(De_next_mm, TEW_hydrus_mm));
        
        fprintf('    Capa superficial (Ze = %.1f cm):\n', Ze_cm);
        fprintf('      W_FC    = %.2f mm\n', W_evap_FC_mm);
        fprintf('      W_actual = %.2f mm\n', W_evap_actual_mm);
        fprintf('      TEW     = %.2f mm\n', TEW_hydrus_mm);
        fprintf('      De      = %.2f mm (%.1f%% de TEW)\n', ...
                De_next_mm, 100*De_next_mm/TEW_hydrus_mm);
    end
    
    fprintf('  Agotamientos HYDRUS → FAO:\n');
    fprintf('    Dr: %.2f → %.2f mm\n', Dr_prev_mm, Dr_next_mm);
    fprintf('    De: %.2f → %.2f mm\n', De_prev_mm, De_next_mm);
    
    results.daily(day_idx).Dr_next_mm = Dr_next_mm;
    results.daily(day_idx).De_next_mm = De_next_mm;
    % Actualizar estado para día k+1
    Dr_prev_mm = Dr_next_mm;
    De_prev_mm = De_next_mm;

    

    %% Cáclulo de reserva hídrica en lazo abierto (para comparar con hydrus) usando las ecuaciones de la FAO-56
  [W_Res_next_mm, W_Res_SL_next, W_Res_next_h, W_Res_SL_next_h, E_FAO56_h, T_FAO56_h, DP_hourly] = ...
    fao.Water_Reserve_FAO56(W_Res_prev, W_Res_SL_prev, E_pot_h, T_pot_h, conf, ET0_hourly, ...
    out, Zr_k_m, p_real_series(k), Prec_hourly, riego_hourly, Zr_m, k)
    % W_Res_prev = W_Res_next_mm;
    % W_Res_SL_prev = W_Res_SL_next;

     %% Cálculo de concentraciones de PAQUI (aquí va tu código Paqui)
    % %% Cáclulo de concentraciones de amonio, nitrito y nitrato con modelo Paqui para comparar con hydrus


% =========================================================
    % [PAQUI] BUCLE HORARIO DE NUTRIENTES 
    % =========================================================
    % Este bloque se ejecuta 24 veces dentro de cada día 'k'
    for h = 1:24

        if k==6
        if h == 8
          a=0;
        end
        end

        % 0. CÁLCULO DEL AGUA EN PUNTO DE MARCHITEZ (WP)
        % Calculamos el agua "no disponible" en mm para sumarla al balance.
        % (1000 * theta_wp * profundidad_raices)
        W_WP_h = 1000 * conf.fao.theta_wp * Zr_k_m; 
        
        % 1. CONSISTENCIA HÍDRICA (Sincronización con FAO-56 Horaria)
        % Definimos el volumen de agua al inicio y al final de la hora
        if h == 1
            R_h_start = W_Res_prev; % Reserva heredada del día k-1
            % results_FAO.Conc_NH4_hourly(k, h) = results_FAO.Conc_NH4_hourly(k-1, 24);
            % results_FAO.Conc_NO2_hourly(k, h) = nutrient_conc_next(2);
            % results_FAO.Conc_NO3_hourly(k, h) = nutrient_conc_next(3);
        else
            R_h_start = W_Res_next_h(h-1); % reserva horaria modelo FAO
        end
        R_h_end = W_Res_next_h(h); % Reserva calculada por la función de tu compañero

        % 2. DEFINICIÓN DE FLUJOS HORARIOS
        % Extraemos los flujos exactos que ha calculado el modelo hídrico
        water_fluxes.R_k    = R_h_start + W_WP_h;  %AQUÍ AÑADIMOS EL VOLUMEN DE AGUA POR DEBAJO DE PUNTO DE MARCHITEZ
        water_fluxes.R_next = R_h_end + W_WP_h;    %AQUÍ AÑADIMOS EL VOLUMEN DE AGUA POR DEBAJO DE PUNTO DE MARCHITEZ
        water_fluxes.T      = T_FAO56_h(h); 
        water_fluxes.E      = E_FAO56_h(h); 
        water_fluxes.I      = riego_hourly(h); 
        water_fluxes.DP     = DP_hourly(h); 
        
        % Concentraciones de entrada (Abono en el riego)
        water_fluxes.I_conc = [conf.nutrientes.cTop_NH4, conf.nutrientes.cTop_NO2, conf.nutrientes.cTop_NO3];

        % 3. PARÁMETROS (Escalado de tasas de transformación)
        % Las tasas SnkL de Hydrus son diarias [1/día]. 
        % Para el balance horario, dividimos por 24 para obtener [1/h].
        nutrient_params.mu1  = conf.solutes(1).SnkL1 / 24; 
        nutrient_params.mu1p = conf.solutes(1).SnkL1p / 24;
        nutrient_params.mu2  = conf.solutes(2).SnkL1 / 24;
        nutrient_params.mu2p = conf.solutes(2).SnkL1p / 24;
        nutrient_params.mu3  = conf.solutes(3).SnkL1 / 24;

        % 4. CÁLCULO DE LA CONCENTRACIÓN (Resolución del balance)
        % Usamos el nombre 'nutrient_conc_next' para evitar el error de variable no reconocida
        nutrient_conc_next = calc_concentrations(nutrient_conc_h, water_fluxes, nutrient_params);

        % 5. ALMACENAMIENTO DE DATOS DE ALTA RESOLUCIÓN
        % Guardamos los resultados en la matriz horaria (Día k, Hora h)
        results_FAO.Conc_NH4_hourly(k, h) = nutrient_conc_next(1);
        results_FAO.Conc_NO2_hourly(k, h) = nutrient_conc_next(2);
        results_FAO.Conc_NO3_hourly(k, h) = nutrient_conc_next(3);

        % 6. ACTUALIZACIÓN DEL ESTADO (Relevo horario)
        nutrient_conc_h = nutrient_conc_next;
    end
    
    % Al finalizar las 24 horas, el estado final 'nutrient_conc_h' queda 
    % listo para ser la condición inicial del día k+1.

    % --- [PAQUI] OBTENER EL PROMEDIO DE HYDRUS PARA VALIDACIÓN. (INTEGRAL) ---

    z_abs_nod = abs(nod.z); % Profundidades en positivo
    idx_raices = (z_abs_nod <= Zr_k_cm); % Solo nos interesan los nodos donde hay raíces
    
    % HYDRUS nos da 24 horas. Vamos a integrarlas una a una.
    if length(nod.t) > 24                                    %HYDRUS, al simular un día, a veces genera 25 pasos de tiempo porque incluye el "tiempo cero".
        idx_h_hydrus = (length(nod.t)-23):length(nod.t);
    else
        idx_h_hydrus = 1:length(nod.t);
    end                                                     
    
    for h_local = 1:24
        h_idx_nod = idx_h_hydrus(h_local); % Posición de la hora en el informe de HYDRUS
        theta_h = nod.theta(idx_raices, h_idx_nod); % Perfil de humedad
        z_h = z_abs_nod(idx_raices); % Profundidades
        
        % Calculamos el volumen total de agua en el suelo (Integral de la humedad)
        vol_total_agua = trapz(z_h, theta_h); % INTEGRAL DE THETA EN Zr
        
        for s = 1:3
            conc_perfil = nod.conc(idx_raices, h_idx_nod, s); %  Extraemos la Concentración en cada nodo calculada por HYdrus

            % Calculamos la Masa Total y la dividimos por el Volumen Total para tener la media
            masa_total = trapz(z_h, theta_h .* conc_perfil); %integral de la masa de soluto

            results_FAO.Conc_Hydrus_Avg(k, h_local, s) = masa_total / vol_total_agua; 
        end
    end

    % =========================================================

    % % Hasta aquí

    % Preparacion de variables de reserva para el siguiente paso del bucle
    W_Res_prev = W_Res_next_mm;
    W_Res_SL_prev = W_Res_SL_next;

    % Almacenamiento de resultados
    % Guardar resultados FAO-56 para comparación posterior
    results_FAO.R_mm(k, :) = W_Res_next_h(:)';              % Reserva horaria
    results_FAO.Rsl_fao_mm(k, :) = W_Res_SL_next_h(:)';     % Agotamiento horario
    results_FAO.T_actual_h(k, :) = T_FAO56_h(:)';           % Transpiración real
    results_FAO.E_actual_h(k, :) = E_FAO56_h(:)';           % Evaporación real
    results_FAO.DP.actual_(k,:) = DP_hourly(:)';            %drenaje profundo
    results_FAO.ETc_h(k, :) = (T_FAO56_h(:) + E_FAO56_h(:))';  % ETc horaria
    results_FAO.R_daily(k) = W_Res_next_mm;                 % Reserva final del día
    results_FAO.De_daily(k) = W_Res_SL_next;                % De final del día
    results_FAO.DP_calculated(k)  = water_fluxes.DP;
    % results_FAO.Conc_NH4_daily(k) = nutrient_concentration_next(1);
    % results_FAO.Conc_NO2_daily(k) = nutrient_concentration_next(2);
    % results_FAO.Conc_NO3_daily(k) = nutrient_concentration_next(3); %descomentar cuando tengas tu función (paqui)
    





end  % Fin del loop diario

%% [10] Guardar resultados finales
fprintf('[10] Guardando resultados...\n');

results_file = fullfile(run_dir, 'results_complete.mat');
save(results_file, 'results', 'conf', 'cl', 'Kcb_day', 'Kcmax_day', ...
     'Zr_day_cm', 'metaK', 'Eev', '-v7.3');
fprintf('   ✓ Guardado en: results_complete.mat\n');

%% ========================================================================
%  SECCIÓN 11: GUARDAR RESULTADOS Y GENERAR GRÁFICOS MEJORADOS
%  ========================================================================
%
%  VERSIÓN MEJORADA:
%  - Mantiene TODOS los gráficos originales con su estilo profesional
%  - Mejora theta_h_evolution con resolución horaria (datos de Nod_Inf.out)
%  - Agrega gráficos de concentraciones de solutos con mismo estilo
%  - Conserva áreas sombreadas, etiquetas, referencias y estadísticas

fprintf('\n');
fprintf('╔═══════════════════════════════════════════════════════════════╗\n');
fprintf('║  SECCIÓN 11: GUARDAR WORKSPACE Y GENERAR GRÁFICOS            ║\n');
fprintf('╚═══════════════════════════════════════════════════════════════╝\n');

%% ========================================================================
%  PARTE 1: GUARDAR WORKSPACE COMPLETO
%  ========================================================================

workspace_file = fullfile(run_dir, 'simulation_workspace.mat');

fprintf('Guardando workspace completo...\n');
save(workspace_file, '-v7.3');  % Formato v7.3 para archivos grandes
fprintf('✓ Workspace guardado: %s\n', workspace_file);
fprintf('  Tamaño: %.2f MB\n', dir(workspace_file).bytes / 1e6);

%% ========================================================================
%  PARTE 2: GUARDAR RESUMEN DE RESULTADOS
%  ========================================================================

results_summary_file = fullfile(run_dir, 'results_summary.mat');

summary = struct();
summary.config = conf;
summary.simulation_info = struct();
summary.simulation_info.n_days = n_days;
summary.simulation_info.start_date = datestr(cl.t(1));
summary.simulation_info.end_date = datestr(cl.t(end));
%summary.simulation_info.execution_time_sec = toc(tic_total);
summary.results_daily = results.daily;

save(results_summary_file, 'summary');
fprintf('✓ Resumen guardado: %s\n', results_summary_file);

%% ========================================================================
%  PARTE 3: PREPARAR DATOS PARA GRÁFICOS
%  ========================================================================

fprintf('\n[11] Generando gráficos de resumen...\n');

plots_dir = fullfile(run_dir, 'plots');
if ~exist(plots_dir, 'dir')
    mkdir(plots_dir);
end

% Extraer series temporales de resultados
n_completed = length(results.daily);
dates = [results.daily.date]';
Dr_series = [results.daily.Dr_next_mm]';
De_series = [results.daily.De_next_mm]';

% Calcular TAW y RAW para cada día (varían con Zr)
Zr_series_m = [results.daily.Zr_cm]' / 100;  % cm -> m
TAW_series = (conf.fao.theta_fc - conf.fao.theta_wp) * Zr_series_m * 1000;  % mm
RAW_series = (conf.fao.theta_fc - theta_P2H) * Zr_series_m * 1000;

% TEW y REW son constantes
TEW_mm = conf.fao.TEW_mm;
REW_mm = conf.fao.REW_mm;

% Agregar resultados FAO-56 a la estructura principal
results.FAO56 = results_FAO;
%% ========================================================================
%  FIGURA 1: Agotamientos FAO-56 CON RESOLUCIÓN HORARIA
%  ========================================================================
%  VERSIÓN MEJORADA:
%  - Lee todos los Nod_Inf.out para obtener θ(z,t) horario
%  - Calcula Dr(t) y De(t) mediante integración trapezoidal en cada timestep
%  - Mantiene el estilo profesional con zonas sombreadas
%  ========================================================================

fprintf('   Generando gráfico de agotamientos con resolución horaria...\n');

% Profundidad de nodos [cm] (debe coincidir con PROFILE.DAT)
z_nodes_cm = linspace(0, -200, 201)';
z_abs_cm = -z_nodes_cm;  % Profundidad absoluta positiva

% Parámetros del suelo
theta_fc = conf.fao.theta_fc;
theta_wp = conf.fao.theta_wp;
Ze_cm = conf.fao.Ze_m * 100;  % Capa de evaporación [cm]

% Vectores para almacenar series temporales horarias
time_hourly_depl = [];  % Tiempo [días]
Dr_hourly = [];         % Agotamiento zona radicular [mm]
De_hourly = [];         % Agotamiento capa superficial [mm]
TAW_hourly = [];        % TAW variable con Zr [mm]
RAW_hourly = [];        % RAW variable con Zr [mm]

fprintf('     Calculando agotamientos horarios desde Nod_Inf.out...\n');

% Loop por todos los días completados
for day = 1:n_completed
    day_dir = fullfile(run_dir,'daily_outputs', sprintf('day_%03d', day));
    nod_file = fullfile(day_dir, 'Nod_Inf.out');
    
    if ~exist(nod_file, 'file')
        warning('Archivo no encontrado: %s', nod_file);
        continue;
    end
    
    % Leer archivo Nod_Inf.out completo
    nod = hydrus.read_Nod_Inf(nod_file);
    if day > 1 && length(nod.t) > 1
        indices = 2:length(nod.t); % Saltamos el primero (t=0)
        nod.t = nod.t(indices);
        nod.theta = nod.theta(:, indices);
        % (En este bloque no usas .head ni .conc, así que con theta basta)
    end
    % Profundidad de raíces para este día [cm]
    Zr_day = Zr_day_cm(day);
    
    % Número de timesteps en este día
    n_timesteps = length(nod.t);
    
    % Loop por cada timestep dentro del día
    for ts = 1:n_timesteps
        % Tiempo absoluto [días]
        t_abs = (day - 1) + nod.t(ts);
        time_hourly_depl(end+1) = t_abs;
        
        % Perfil θ(z) en este timestep
        theta_profile = nod.theta(:, ts);
        
        % ================================================================
        % CÁLCULO Dr - ZONA RADICULAR
        % ================================================================
        % Índices dentro de la zona radicular
        idx_root = z_abs_cm <= Zr_day;
        
        if sum(idx_root) < 2
            % Zona muy pequeña, usar valor previo o cero
            Dr_hourly(end+1) = 0;
            TAW_hourly(end+1) = 0;
            RAW_hourly(end+1) = 0;
        else
            % Integrar θ(z) en zona radicular
            z_root = z_abs_cm(idx_root);
            theta_root = theta_profile(idx_root);
            W_actual_mm = trapz(z_root, theta_root) * 10;  % [mm]
            
            % Agua a capacidad de campo
            W_FC_mm = theta_fc * Zr_day * 10;
            
            % Agua en punto marchitez
            W_WP_mm = theta_wp * Zr_day * 10;
            
            % TAW
            TAW_mm = W_FC_mm - W_WP_mm;
            
            % Agotamiento Dr
            if W_actual_mm > W_FC_mm
                Dr_mm = 0;
            else
                Dr_mm = W_FC_mm - W_actual_mm;
            end
            
            % Limitar a [0, TAW]
            Dr_mm = max(0, min(Dr_mm, TAW_mm));
            
            % RAW basado en P2H
            W_P2H_mm = theta_P2H * Zr_day * 10;
            RAW_mm = W_FC_mm - W_P2H_mm;
            
            Dr_hourly(end+1) = Dr_mm;
            TAW_hourly(end+1) = TAW_mm;
            RAW_hourly(end+1) = RAW_mm;
        end
        
        % ================================================================
        % CÁLCULO De - CAPA SUPERFICIAL
        % ================================================================
        % Índices en capa superficial
        idx_evap = z_abs_cm <= Ze_cm;
        
        if sum(idx_evap) < 2
            De_hourly(end+1) = 0;
        else
            % Integrar θ(z) en capa superficial
            z_evap = z_abs_cm(idx_evap);
            theta_evap = theta_profile(idx_evap);
            W_evap_actual_mm = trapz(z_evap, theta_evap) * 10;
            
            % Agua a capacidad de campo
            W_evap_FC_mm = theta_fc * Ze_cm * 10;
            
            % Agua mínima (0.5 × WP según FAO-56)
            W_evap_min_mm = 0.5 * theta_wp * Ze_cm * 10;
            
            % TEW
            TEW_mm = W_evap_FC_mm - W_evap_min_mm;
            
            % Agotamiento De
            if W_evap_actual_mm > W_evap_FC_mm
                De_mm = 0;
            else
                De_mm = W_evap_FC_mm - W_evap_actual_mm;
            end
            
            % Limitar a [0, TEW]
            De_mm = max(0, min(De_mm, TEW_mm));
            
            De_hourly(end+1) = De_mm;
        end
    end
    
    if mod(day, 10) == 0
        fprintf('       Día %d/%d procesado\n', day, n_completed);
    end
end

fprintf('     ✓ Agotamientos horarios calculados: %d timesteps\n', length(time_hourly_depl));

% Convertir a vectores columna para facilitar operaciones
time_hourly_depl = time_hourly_depl(:);
Dr_hourly = Dr_hourly(:);
De_hourly = De_hourly(:);
TAW_hourly = TAW_hourly(:);
RAW_hourly = RAW_hourly(:);

% TEW y REW son constantes (capa superficial fija)
TEW_mm = conf.fao.TEW_mm;
REW_mm = conf.fao.REW_mm;

%% ========================================================================
%  FIGURA 2: ESTADO HÍDRICO DEL SUELO CON RESOLUCIÓN HORARIA
%  ========================================================================
%  - Subplot 1: Agotamiento zona radicular (Dr)
%  - Subplot 2: Agotamiento capa superficial (De)
%  - Subplot 3: Reserva hídrica zona radicular (R) ⭐ NUEVO
%  ========================================================================

fprintf('   Generando gráfico de estado hídrico con resolución horaria...\n');

% Profundidad de nodos [cm] (debe coincidir con PROFILE.DAT)
z_nodes_cm = linspace(conf.perfil.z_top, conf.perfil.z_bottom, conf.perfil.n_nodes)';
z_abs_cm = -z_nodes_cm;  % Profundidad absoluta positiva

% Parámetros del suelo
theta_fc = conf.fao.theta_fc;
theta_wp = conf.fao.theta_wp;
theta_s = conf.soil.theta_s;
Ze_cm = conf.fao.Ze_m * 100;  % Capa de evaporación [cm]

% Vectores para almacenar series temporales horarias
time_hourly_depl = [];  % Tiempo [días]
Dr_hourly = [];         % Agotamiento zona radicular [mm]
De_hourly = [];         % Agotamiento capa superficial [mm]
TAW_hourly = [];        % TAW variable con Zr [mm]
RAW_hourly = [];        % RAW variable con Zr [mm]

% ⭐ NUEVOS vectores para Reserva Hídrica
R_hourly = [];          % Reserva actual [mm]
R_wp_hourly = [];       % Reserva en punto marchitez [mm]
R_RAW_hourly = [];      % Reserva de agua fácilmente disponible [mm]
R_fc_hourly = [];       % Reserva a capacidad de campo [mm]
R_max_hourly = [];      % Reserva máxima (saturación) [mm]
R_sl_hourly = [];       % Reserva hídrica en la capa superficial [mm]
fprintf('     Calculando agotamientos y reservas horarias desde Nod_Inf.out...\n');

% Loop por todos los días completados
for day = 1:n_completed
    day_dir = fullfile(run_dir,'daily_outputs', sprintf('day_%03d', day));
    nod_file = fullfile(day_dir, 'Nod_Inf.out');
    
    if ~exist(nod_file, 'file')
        warning('Archivo no encontrado: %s', nod_file);
        continue;
    end
    
    % Leer archivo Nod_Inf.out completo
    nod = hydrus.read_Nod_Inf(nod_file);
    
    if day > 1 && length(nod.t) > 1
        indices = 2:length(nod.t); % Saltamos el primero (t=0)
        nod.t = nod.t(indices);
        nod.theta = nod.theta(:, indices);
        % (Aquí no usamos nod.head ni nod.conc, así que basta con theta)
    end
    
    % Profundidad de raíces para este día [cm]
    Zr_day = Zr_day_cm(day);
    
    % Número de timesteps en este día
    n_timesteps = length(nod.t);
    
    % Loop por cada timestep dentro del día
    for ts = 1:n_timesteps
        % Tiempo absoluto [días]
        t_abs = (day - 1) + nod.t(ts);
        time_hourly_depl(end+1) = t_abs;
        
        % Perfil θ(z) en este timestep
        theta_profile = nod.theta(:, ts);
        
        % ================================================================
        % CÁLCULO Dr y R - ZONA RADICULAR
        % ================================================================
        % Índices dentro de la zona radicular
        idx_root = z_abs_cm <= Zr_day;
        
        if sum(idx_root) < 2
            % Zona muy pequeña, usar valores cero/previos
            Dr_hourly(end+1) = 0;
            TAW_hourly(end+1) = 0;
            RAW_hourly(end+1) = 0;
            R_hourly(end+1) = 0;
            R_wp_hourly(end+1) = 0;
            R_RAW_hourly(end+1) = 0;
            R_fc_hourly(end+1) = 0;
            R_max_hourly(end+1) = 0;
            R_sl_hourly(end+1) = 0;
        else
            % Integrar θ(z) en zona radicular
            z_root = z_abs_cm(idx_root);
            theta_root = theta_profile(idx_root);
            W_actual_mm = trapz(z_root, theta_root) * 10;  % [mm]
            
            % Referencias de agua
            W_WP_mm = theta_wp * Zr_day * 10;      % Punto marchitez
            W_FC_mm = theta_fc * Zr_day * 10;      % Capacidad de campo
            W_P2H_mm = theta_P2H * Zr_day * 10;    % Inicio estrés
            W_sat_mm = theta_s * Zr_day * 10;      % Saturación
            
            % TAW y RAW
            TAW_mm = W_FC_mm - W_WP_mm;
            RAW_mm = W_FC_mm - W_P2H_mm;
            
            % Agotamiento Dr
            if W_actual_mm > W_FC_mm
                Dr_mm = 0;
            else
                Dr_mm = W_FC_mm - W_actual_mm;
            end
            Dr_mm = max(0, min(Dr_mm, TAW_mm));
            
            % ⭐ RESERVA HÍDRICA
            R_mm = W_actual_mm-W_WP_mm;                    % Reserva actual
            R_wp_mm = W_WP_mm-W_WP_mm;                     % Reserva en WP
            R_RAW_mm = W_P2H_mm-W_WP_mm;                   % Reserva fácilmente disponible
            R_fc_mm = W_FC_mm-W_WP_mm;                     % Reserva en FC
            R_max_mm = W_sat_mm-W_WP_mm;                   % Reserva máxima
            Rsl_mm = W_evap_actual_mm-W_evap_min_mm; 
            % Guardar valores
            Dr_hourly(end+1) = Dr_mm;
            TAW_hourly(end+1) = TAW_mm;
            RAW_hourly(end+1) = RAW_mm;
            
            R_hourly(end+1) = R_mm;
            R_wp_hourly(end+1) = R_wp_mm;
            R_RAW_hourly(end+1) = R_RAW_mm;
            R_fc_hourly(end+1) = R_fc_mm;
            R_max_hourly(end+1) = R_max_mm;
            R_sl_hourly(end+1) = Rsl_mm;
        end
        
        % ================================================================
        % CÁLCULO De - CAPA SUPERFICIAL
        % ================================================================
        % Índices en capa superficial
        idx_evap = z_abs_cm <= Ze_cm;
        
        if sum(idx_evap) < 2
            De_hourly(end+1) = 0;
        else
            % Integrar θ(z) en capa superficial
            z_evap = z_abs_cm(idx_evap);
            theta_evap = theta_profile(idx_evap);
            W_evap_actual_mm = trapz(z_evap, theta_evap) * 10;
            
            % Agua a capacidad de campo
            W_evap_FC_mm = theta_fc * Ze_cm * 10;
            
            % Agua mínima (0.5 × WP según FAO-56)
            W_evap_min_mm = 0.5 * theta_wp * Ze_cm * 10;
            
            % TEW
            TEW_mm = W_evap_FC_mm - W_evap_min_mm;
            
            % Agotamiento De
            if W_evap_actual_mm > W_evap_FC_mm
                De_mm = 0;
            else
                De_mm = W_evap_FC_mm - W_evap_actual_mm;
            end
            
            % Limitar a [0, TEW]
            De_mm = max(0, min(De_mm, TEW_mm));
            
            De_hourly(end+1) = De_mm;
        end
    end
    
    if mod(day, 10) == 0
        fprintf('       Día %d/%d procesado\n', day, n_completed);
    end
end

fprintf('     ✓ Estado hídrico horario calculado: %d timesteps\n', length(time_hourly_depl));

% Convertir a vectores columna
time_hourly_depl = time_hourly_depl(:);
Dr_hourly = Dr_hourly(:);
De_hourly = De_hourly(:);
TAW_hourly = TAW_hourly(:);
RAW_hourly = RAW_hourly(:);

R_hourly = R_hourly(:);
R_wp_hourly = R_wp_hourly(:);
R_RAW_hourly = R_RAW_hourly(:);
R_fc_hourly = R_fc_hourly(:);
R_max_hourly = R_max_hourly(:);
R_sl_hourly = R_sl_hourly(:);

% TEW y REW son constantes (capa superficial fija)
TEW_mm = conf.fao.TEW_mm;
REW_mm = conf.fao.REW_mm;
Rsl_max_mm = 1000*(conf.soil.theta_s-0.5*conf.fao.theta_wp)*conf.fao.Ze_m;
Rsl_TEW_mm = TEW_mm;
Rsl_REW_mm = TEW_mm - REW_mm;

% %% ========================================================================
% %  FIGURA 1: AGOTAMIENTOS (Dr y De)
% %  ========================================================================
% 
% fig1 = figure('Position', [100, 100, 1200, 800]);
% 
% % ========================================================================
% % Subplot 1: Agotamiento zona radicular (Dr) - HORARIO
% % ========================================================================
% subplot(2,1,1);
% hold on;
% 
% % Áreas sombreadas
% fill([time_hourly_depl(1); time_hourly_depl(end); time_hourly_depl(end); time_hourly_depl(1)], ...
%      [0; 0; max(RAW_hourly); max(RAW_hourly)], ...
%      [0.8 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3);
% text(mean(time_hourly_depl), max(TAW_hourly)/2, 'Sin estrés', ...
%      'HorizontalAlignment', 'center', 'FontSize', 10, 'Color', [0 0.5 0]);
% 
% fill([time_hourly_depl(1); time_hourly_depl(end); time_hourly_depl(end); time_hourly_depl(1)], ...
%      [max(RAW_hourly); max(RAW_hourly); max(TAW_hourly); max(TAW_hourly)], ...
%      [1.0 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3);
% text(mean(time_hourly_depl), (max(RAW_hourly) + max(TAW_hourly))/2, ...
%      'Estrés moderado', 'HorizontalAlignment', 'center', 'FontSize', 10, 'Color', [0.6 0.4 0]);
% 
% % Líneas de referencia
% h1 = plot(time_hourly_depl, TAW_hourly, 'r--', 'LineWidth', 1.5, ...
%           'DisplayName', 'TAW (agua total disponible)');
% h2 = plot(time_hourly_depl, RAW_hourly, 'g--', 'LineWidth', 1.5, ...
%           'DisplayName', 'RAW (agua fácilmente disponible)');
% h3 = plot(time_hourly_depl, Dr_hourly, 'b-', 'LineWidth', 2, ...
%           'DisplayName', 'Dr (agotamiento real)');
% 
% ylabel('Agotamiento [mm]');
% title('Evolución del agotamiento en zona radicular (Dr) - Resolución Horaria');
% legend([h1, h2, h3], 'Location', 'best');
% grid on;
% xlim([time_hourly_depl(1), time_hourly_depl(end)]);
% ylim([0, max(TAW_hourly)*1.1]);
% hold off;
% 
% % ========================================================================
% % Subplot 2: Agotamiento capa superficial (De) - HORARIO
% % ========================================================================
% subplot(2,1,2);
% hold on;
% 
% fill([time_hourly_depl(1); time_hourly_depl(end); time_hourly_depl(end); time_hourly_depl(1)], ...
%      [0; 0; REW_mm; REW_mm], ...
%      [0.8 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3);
% text(mean(time_hourly_depl), REW_mm/2, 'Evaporación alta', ...
%      'HorizontalAlignment', 'center', 'FontSize', 10, 'Color', [0 0.5 0]);
% 
% fill([time_hourly_depl(1); time_hourly_depl(end); time_hourly_depl(end); time_hourly_depl(1)], ...
%      [REW_mm; REW_mm; TEW_mm; TEW_mm], ...
%      [1.0 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3);
% text(mean(time_hourly_depl), (REW_mm + TEW_mm)/2, 'Evaporación reducida', ...
%      'HorizontalAlignment', 'center', 'FontSize', 10, 'Color', [0.6 0.4 0]);
% 
% h4 = plot([time_hourly_depl(1), time_hourly_depl(end)], [TEW_mm, TEW_mm], ...
%           'r--', 'LineWidth', 1.5, 'DisplayName', 'TEW (agua total evaporable)');
% h5 = plot([time_hourly_depl(1), time_hourly_depl(end)], [REW_mm, REW_mm], ...
%           'g--', 'LineWidth', 1.5, 'DisplayName', 'REW (agua fácilmente evaporable)');
% h6 = plot(time_hourly_depl, De_hourly, 'b-', 'LineWidth', 2, ...
%           'DisplayName', 'De (agotamiento real)');
% 
% ylabel('Agotamiento [mm]');
% xlabel('Tiempo [días]');
% title('Evolución del agotamiento en capa superficial (De) - Resolución Horaria');
% legend([h4, h5, h6], 'Location', 'best');
% grid on;
% xlim([time_hourly_depl(1), time_hourly_depl(end)]);
% ylim([0, TEW_mm*1.2]);
% hold off;
% 
% % Guardar figura de agotamientos
% saveas(fig1, fullfile(plots_dir, 'fao_depletion_evolution.png'));
% fprintf('   ✓ fao_depletion_evolution.png (Dr y De - resolución horaria)\n');

%% ========================================================================
%  FIGURA 2: RESERVAS (R_sl y R)
%  ========================================================================

fig2 = figure('Position', [150, 150, 1200, 800]);

% ========================================================================
% Subplot 1: RESERVA HÍDRICA CAPA SUPERFICIAL (Rsl)
% ========================================================================
subplot(2,1,1);
hold on;

% ====================================================================
% ZONAS SOMBREADAS - CAPA SUPERFICIAL
% ====================================================================

% Zona 1: Evaporación reducida (Amarillo)
fill([time_hourly_depl(1); time_hourly_depl(end); time_hourly_depl(end); time_hourly_depl(1)], ...
     [0; 0; Rsl_REW_mm; Rsl_REW_mm], ...
     [1.0 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3);
text(0.75*max(time_hourly_depl), (Rsl_REW_mm)/2, ...
     'Evaporación reducida', 'HorizontalAlignment', 'center', 'FontSize', 9, ...
     'Color', [0.6 0.4 0], 'FontWeight', 'bold');

% Zona 2: Sin reducción de evaporación (Verde)
fill([time_hourly_depl(1); time_hourly_depl(end); time_hourly_depl(end); time_hourly_depl(1)], ...
     [Rsl_REW_mm; Rsl_REW_mm; Rsl_TEW_mm; Rsl_TEW_mm], ...
     [0.8 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3);
text(0.75*max(time_hourly_depl), (Rsl_REW_mm + Rsl_TEW_mm)/2, ...
     'Sin reducción de evaporación', 'HorizontalAlignment', 'center', 'FontSize', 9, ...
     'Color', [0 0.5 0], 'FontWeight', 'bold');

% Zona 3: Saturación/Exceso (Azul claro)
fill([time_hourly_depl(1); time_hourly_depl(end); time_hourly_depl(end); time_hourly_depl(1)], ...
     [Rsl_TEW_mm; Rsl_TEW_mm; Rsl_max_mm; Rsl_max_mm], ...
     [0.7 0.9 1.0], 'EdgeColor', 'none', 'FaceAlpha', 0.3);
text(0.75*max(time_hourly_depl), (Rsl_TEW_mm + Rsl_max_mm)/2, ...
     'Saturación/Exceso', 'HorizontalAlignment', 'center', 'FontSize', 9, ...
     'Color', [0 0.3 0.7], 'FontWeight', 'bold');

% ====================================================================
% LÍNEAS DE REFERENCIA - CAPA SUPERFICIAL
% ====================================================================

h12 = plot(time_hourly_depl, Rsl_REW_mm*ones(length(time_hourly_depl),1), ...
          'Color', [0.9 0.6 0], 'LineWidth', 1.5, 'LineStyle', '--', ...
          'DisplayName', 'Rsl_{REW} (inicio reducción evap.)');

h13 = plot(time_hourly_depl, Rsl_TEW_mm*ones(length(time_hourly_depl),1), ...
          'g--', 'LineWidth', 1.5, ...
          'DisplayName', 'Rsl_{TEW} (capacidad de campo)');

h14 = plot(time_hourly_depl, Rsl_max_mm*ones(length(time_hourly_depl),1), ...
          'b-', 'LineWidth', 1.5, ...
          'DisplayName', 'Rsl_{max} (saturación)');

% Reserva actual capa superficial
h15 = plot(time_hourly_depl, R_sl_hourly, 'k-', 'LineWidth', 2.5, ...
           'DisplayName', 'Rsl (reserva capa superficial)');

% Línea de comparación FAO-56 (lazo abierto)
if isfield(results, 'FAO56')
    % Crear vector temporal continuo (días + horas)
    t_FAO_hourly = [];
    R_sl_FAO_hourly = [];

    for d = 1:size(results.FAO56.R_mm, 1)
        t_day = linspace(d-1, d, 24);  % 24 puntos entre día d-1 y d
        t_FAO_hourly = [t_FAO_hourly; t_day(:)];
        R_sl_FAO_hourly = [R_sl_FAO_hourly; results_FAO.Rsl_fao_mm(d, :)'];
    end

    % Plotear línea de comparación
    h17 = plot(t_FAO_hourly, R_sl_FAO_hourly, '--', 'Color', [0.8 0.4 0], ...
         'LineWidth', 1.5, 'DisplayName', 'FAO-56 (Lazo Abierto)');

    % Leyenda con FAO-56
    legend([h15, h17, h12, h13, h14], 'Location', 'best', 'NumColumns', 2);
else
    % Leyenda sin FAO-56
    legend([h15, h12, h13, h14], 'Location', 'best', 'NumColumns', 2);
end
ylabel('Reserva hídrica [mm]');
title('Evolución de la Reserva Hídrica en Capa Superficial (Rsl) - Resolución Horaria');
legend([h15, h12, h13, h14], 'Location', 'best', 'NumColumns', 2);
grid on;
xlim([time_hourly_depl(1), time_hourly_depl(end)]);
ylim([0, Rsl_max_mm*1.05]);
hold off;

% ========================================================================
% Subplot 2: RESERVA HÍDRICA ZONA RADICULAR (R)
% ========================================================================
subplot(2,1,2);
hold on;

% ====================================================================
% ZONAS SOMBREADAS - ZONA RADICULAR
% ====================================================================

% Zona 1: R < R_wp (MARCHITEZ - Rojo)
fill([time_hourly_depl(1); time_hourly_depl(end); time_hourly_depl(end); time_hourly_depl(1)], ...
     [0; 0; min(R_wp_hourly); min(R_wp_hourly)], ...
     [1.0 0.7 0.7], 'EdgeColor', 'none', 'FaceAlpha', 0.3);

% Zona 2: R_wp < R < R_RAW (ESTRÉS MODERADO - Amarillo)
fill([time_hourly_depl(1); time_hourly_depl(end); time_hourly_depl(end); time_hourly_depl(1)], ...
     [min(R_wp_hourly); min(R_wp_hourly); min(R_RAW_hourly); min(R_RAW_hourly)], ...
     [1.0 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3);
text(0.75*max(time_hourly_depl), (max(R_RAW_hourly))/2, ...
     'Estrés moderado', 'HorizontalAlignment', 'center', 'FontSize', 9, ...
     'Color', [0.6 0.4 0], 'FontWeight', 'bold');

% Zona 3: R_RAW < R < R_fc (SIN ESTRÉS - Verde)
fill([time_hourly_depl(1); time_hourly_depl(end); time_hourly_depl(end); time_hourly_depl(1)], ...
     [min(R_RAW_hourly); min(R_RAW_hourly); min(R_fc_hourly); min(R_fc_hourly)], ...
     [0.8 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3);
text(0.75*max(time_hourly_depl), (max(R_RAW_hourly) + max(R_fc_hourly))/2, ...
     'Sin estrés', 'HorizontalAlignment', 'center', 'FontSize', 9, ...
     'Color', [0 0.5 0], 'FontWeight', 'bold');

% Zona 4: R_fc < R < R_max (SATURACIÓN - Azul claro)
fill([time_hourly_depl(1); time_hourly_depl(end); time_hourly_depl(end); time_hourly_depl(1)], ...
     [min(R_fc_hourly); min(R_fc_hourly); max(R_max_hourly); max(R_max_hourly)], ...
     [0.7 0.9 1.0], 'EdgeColor', 'none', 'FaceAlpha', 0.3);
text(0.75*max(time_hourly_depl), (max(R_fc_hourly) + max(R_max_hourly))/2, ...
     'Saturación/Exceso', 'HorizontalAlignment', 'center', 'FontSize', 9, ...
     'Color', [0 0.3 0.7], 'FontWeight', 'bold');

% ====================================================================
% LÍNEAS DE REFERENCIA - ZONA RADICULAR
% ====================================================================

% R_wp (punto marchitez) - rojo
h7 = plot(time_hourly_depl, R_wp_hourly, 'r-', 'LineWidth', 1.5, ...
          'DisplayName', 'R_{wp} (punto marchitez)');

% R_RAW (inicio estrés) - amarillo/naranja
h8 = plot(time_hourly_depl, R_RAW_hourly, 'Color', [0.9 0.6 0], ...
          'LineWidth', 1.5, 'LineStyle', '--', ...
          'DisplayName', 'R_{RAW} (inicio estrés)');

% R_fc (capacidad de campo) - verde
h9 = plot(time_hourly_depl, R_fc_hourly, 'g--', 'LineWidth', 1.5, ...
          'DisplayName', 'R_{FC} (capacidad de campo)');

% R_max (saturación) - azul
h10 = plot(time_hourly_depl, R_max_hourly, 'b-', 'LineWidth', 1.5, ...
           'DisplayName', 'R_{max} (saturación)');

% ====================================================================
% RESERVA ACTUAL ZONA RADICULAR (serie principal)
% ====================================================================
h11 = plot(time_hourly_depl, R_hourly, 'k-', 'LineWidth', 2.5, ...
           'DisplayName', 'R (reserva actual)');

% Línea de comparación FAO-56 (lazo abierto)
if isfield(results, 'FAO56')
    % Crear vector temporal continuo (días + horas)
    t_FAO_hourly = [];
    R_FAO_hourly = [];
    R_sl_FAO_hourly = [];

    for d = 1:size(results.FAO56.R_mm, 1)
        t_day = linspace(d-1, d, 24);  % 24 puntos entre día d-1 y d
        t_FAO_hourly = [t_FAO_hourly; t_day(:)];
        R_FAO_hourly = [R_FAO_hourly; results.FAO56.R_mm(d, :)'];
        R_sl_FAO_hourly = [R_sl_FAO_hourly; results_FAO.Rsl_fao_mm(d, :)'];
    end

    % Plotear línea de comparación
    h16 = plot(t_FAO_hourly, R_FAO_hourly, '-', 'Color', [0.8 0.4 0], ...
         'LineWidth', 1.5, 'DisplayName', 'FAO-56 (Lazo Abierto)');

    % Leyenda con FAO-56
    legend([h11, h16, h7, h8, h9, h10], 'Location', 'best', 'NumColumns', 2);
else
    % Leyenda sin FAO-56
    legend([h11, h7, h8, h9, h10], 'Location', 'best', 'NumColumns', 2);
end

ylabel('Reserva hídrica [mm]');
xlabel('Tiempo [días]');
title('Evolución de la Reserva Hídrica en Zona Radicular (R) - Resolución Horaria');
grid on;
xlim([time_hourly_depl(1), time_hourly_depl(end)]);
ylim([0, max(R_max_hourly)*1.05]);
hold off;

% Guardar figura de reservas
saveas(fig2, fullfile(plots_dir, 'fao_reserve_evolution.png'));
fprintf('   ✓ fao_reserve_evolution.png (Rsl y R - resolución horaria)\n');

% %% ========================================================================
% %  FIGURA 2: Componentes ET (MANTENER ESTILO ORIGINAL)
% %  ========================================================================
% 
% fprintf('   Generando gráfico de componentes ET...\n');
% 
% ET0_series = zeros(n_completed, 1);
% E_pot_series = zeros(n_completed, 1);
% T_pot_series = zeros(n_completed, 1);
% ETc_pot_series = zeros(n_completed, 1);
% 
% for i = 1:n_completed
%     if isfield(results.daily(i), 'fao') && ~isempty(results.daily(i).fao)
%         ET0_series(i) = results.daily(i).fao.ET0_mm;
%         E_pot_series(i) = results.daily(i).fao.E_pot_mm;
%         T_pot_series(i) = results.daily(i).fao.T_pot_mm;
%         ETc_pot_series(i) = E_pot_series(i) + T_pot_series(i);
%     end
% end
% 
% fig2 = figure('Position', [150, 150, 1400, 700]);
% 
% % Subplot 1: Componentes individuales
% subplot(2,1,1);
% hold on;
% plot(dates, ET0_series, 'k-', 'LineWidth', 1.5, 'DisplayName', 'ET_0 (referencia)');
% plot(dates, E_pot_series, 'b-', 'LineWidth', 1.5, 'DisplayName', 'E_{pot} (evaporación potencial)');
% plot(dates, T_pot_series, 'g-', 'LineWidth', 1.5, 'DisplayName', 'T_{pot} (transpiración potencial)');
% plot(dates, ETc_pot_series, 'r-', 'LineWidth', 2, 'DisplayName', 'ETc_{pot} = E_{pot} + T_{pot}');
% ylabel('ET [mm/día]');
% title('Componentes de evapotranspiración');
% legend('Location', 'best');
% grid on;
% xlim([dates(1), dates(end)]);
% hold off;
% 
% % Subplot 2: Comparación ET0 vs ETc_pot
% subplot(2,1,2);
% hold on;
% 
% h1 = fill([dates; flipud(dates)], ...
%           [ET0_series; flipud(ETc_pot_series)], ...
%           [0.8 0.9 1.0], 'EdgeColor', 'none', 'FaceAlpha', 0.3, ...
%           'DisplayName', 'Diferencia ET_0 - ETc_{pot}');
% 
% h2 = plot(dates, ET0_series, 'k-', 'LineWidth', 2, 'DisplayName', 'ET_0 (referencia)');
% h3 = plot(dates, ETc_pot_series, 'r-', 'LineWidth', 2, 'DisplayName', 'ETc_{pot} (demanda del cultivo)');
% 
% ET0_mean = mean(ET0_series);
% ETc_mean = mean(ETc_pot_series);
% Kc_mean = ETc_mean / ET0_mean;
% 
% plot([dates(1), dates(end)], [ETc_mean, ETc_mean], 'r--', 'LineWidth', 1, ...
%      'HandleVisibility', 'off');
% text(dates(round(end*0.95)), ETc_mean, sprintf('Media ETc = %.2f mm/d', ETc_mean), ...
%      'VerticalAlignment', 'bottom', 'HorizontalAlignment', 'right', ...
%      'BackgroundColor', 'white', 'EdgeColor', 'red', 'FontSize', 9);
% 
% ylabel('ET [mm/día]');
% xlabel('Fecha');
% title(sprintf('Evapotranspiración: ET_0 vs ETc_{pot} (K_c medio = %.2f)', Kc_mean));
% legend([h2, h3, h1], 'Location', 'best');
% grid on;
% xlim([dates(1), dates(end)]);
% hold off;
% 
% saveas(fig2, fullfile(plots_dir, 'et_components.png'));
% fprintf('   ✓ et_components.png\n');
% 
% %% ========================================================================
% %  FIGURA 3: Coeficientes cultivo y raíces (MANTENER ORIGINAL)
% %  ========================================================================
% 
% fig3 = figure('Position', [200, 200, 1200, 800]);
% 
% subplot(3,1,1);
% plot(metaK.t_daily, Kcb_day, 'b-', 'LineWidth', 1.5); hold on;
% plot(metaK.t_daily, Kcmax_day, 'r--', 'LineWidth', 1);
% ylabel('Coeficiente [-]');
% title('Coeficientes de cultivo');
% legend('Kcb', 'Kcmax');
% grid on;
% 
% subplot(3,1,2);
% plot(metaK.t_daily, Zr_day_cm, 'g-', 'LineWidth', 1.5);
% ylabel('Profundidad [cm]');
% title('Profundidad de raíces');
% grid on;
% 
% subplot(3,1,3);
% plot(metaK.t_daily, h_day*100, 'm-', 'LineWidth', 1.5);
% ylabel('Altura [cm]');
% xlabel('Fecha');
% title('Altura del cultivo');
% grid on;
% 
% saveas(fig3, fullfile(plots_dir, 'crop_parameters.png'));
% fprintf('   ✓ crop_parameters.png\n');
% 
% %% ========================================================================
% %  FIGURA 4: θ(t) y h(t) - VERSIÓN MEJORADA CON DATOS HORARIOS
% %  ========================================================================
% 
% fprintf('   Generando gráfico de θ(t) y h(t) con resolución horaria...\n');
% 
% % Profundidades de interés [cm]
% z_depths_cm = -conf.plots.z_theta_cm;
% 
% %% Leer datos horarios de todos los Nod_Inf.out
% daily_dir = fullfile(run_dir, 'daily_outputs');
% 
% time_hourly = [];      % Tiempo absoluto [días]
% theta_hourly = [];     % [n_depths x n_timesteps]
% h_hourly = [];         % [n_depths x n_timesteps]
% z_profile_cm = [];
% 
% fprintf('     Leyendo datos horarios de Nod_Inf.out...\n');
% 
% for day = 1:n_completed
%     day_dir = fullfile(daily_dir, sprintf('day_%03d', day));
%     nod_file = fullfile(day_dir, 'Nod_Inf.out');
% 
%     if ~exist(nod_file, 'file')
%         continue;
%     end
% 
%     % Leer archivo completo
%     nod = hydrus.read_Nod_Inf(nod_file);
%     if day > 1 && length(nod.t) > 1
%         indices = 2:length(nod.t); % Saltamos el primero
%         nod.t = nod.t(indices);
%         nod.theta = nod.theta(:, indices);
%         nod.head = nod.head(:, indices); % Aquí SÍ usas .head
%     end
% 
%     % Primera vez: definir profundidades y encontrar índices
%     if isempty(z_profile_cm)
%         z_profile_cm = nod.z;  % [cm] (ya negativos)
% 
%         % Encontrar índices de profundidades de interés
%         idx_depths = zeros(size(z_depths_cm));
%         for i = 1:length(z_depths_cm)
%             [~, idx_depths(i)] = min(abs(z_profile_cm + z_depths_cm(i)));
%         end
%     end
% 
%     % Agregar tiempos (convertir a días absolutos)
%     t_abs = (day - 1) + nod.t;
%     time_hourly = [time_hourly; t_abs];
% 
%     % Extraer θ y h en profundidades de interés
%     theta_hourly = [theta_hourly, nod.theta(idx_depths, :)];
%     h_hourly = [h_hourly, nod.head(idx_depths, :)];
% 
%     if mod(day, 10) == 0
%         fprintf('       Día %d/%d procesado\n', day, n_completed);
%     end
% end
% 
% fprintf('     ✓ Datos horarios agregados: %d timesteps totales\n', length(time_hourly));
% 
% %% Crear figura con datos horarios
% if ~isempty(theta_hourly)
%     fig4 = figure('Position', [250, 250, 1400, 900]);
% 
%     % ====================================================================
%     % SUBPLOT 1: Contenido volumétrico θ(t) - RESOLUCIÓN HORARIA
%     % ====================================================================
%     subplot(2,1,1);
%     hold on;
% 
%     % Líneas de referencia
%     h_fc = plot([time_hourly(1), time_hourly(end)], ...
%                 [conf.fao.theta_fc, conf.fao.theta_fc], ...
%                 'k--', 'LineWidth', 2, 'DisplayName', '\theta_{FC}');
%     h_wp = plot([time_hourly(1), time_hourly(end)], ...
%                 [conf.fao.theta_wp, conf.fao.theta_wp], ...
%                 'k:', 'LineWidth', 2, 'DisplayName', '\theta_{WP}');
%     h_P2H = plot([time_hourly(1), time_hourly(end)], ...
%                 [theta_P2H, theta_P2H], ...
%                 'k-', 'LineWidth', 2, 'DisplayName', '\theta_{P2H}');
% 
%     % θ medio en zona radicular (si existe)
%     % if exist('theta_mean_series', 'var') && ~isempty(theta_mean_series)
%     %     h_mean = plot(dates, theta_mean_series, ...
%     %                 'b--', 'LineWidth', 2, 'DisplayName', '\theta_{mean}');
%     % end
% 
%     % Graficar evolución horaria para cada profundidad
%     colors = lines(length(z_depths_cm));
%     handles_theta = [];
% 
%     for i = 1:length(z_depths_cm)
%         h = plot(time_hourly, theta_hourly(i, :), '-', ...
%                  'LineWidth', 1.2, 'Color', colors(i, :), ...
%                  'DisplayName', sprintf('z = %.0f cm', z_depths_cm(i)));
%         handles_theta(end+1) = h;
%     end
% 
%     ylabel('\theta [m³/m³]');
%     title('Evolución del contenido volumétrico de agua (Resolución Horaria)');
%     if exist('h_mean', 'var')
%         legend([h_fc, h_wp, h_P2H, h_mean, handles_theta], 'Location', 'best', 'NumColumns', 2);
%     else
%         legend([h_fc, h_wp, h_P2H, handles_theta], 'Location', 'best', 'NumColumns', 2);
%     end
%     grid on;
%     xlim([time_hourly(1), time_hourly(end)]);
%     ylim([max(0, conf.fao.theta_wp - 0.02), conf.soil.theta_s + 0.05]);
%     hold off;
% 
%     % ====================================================================
%     % SUBPLOT 2: Presión h(t) - RESOLUCIÓN HORARIA
%     % ====================================================================
%     subplot(2,1,2);
%     hold on;
% 
%     % Graficar h(t) para cada profundidad
%     handles_h = [];
% 
%     for i = 1:length(z_depths_cm)
%         h = plot(time_hourly, h_hourly(i, :), '-', ...
%             'LineWidth', 1.2, 'Color', colors(i, :), ...
%             'DisplayName', sprintf('z = %.0f cm', z_depths_cm(i)));
%         handles_h(end+1) = h;
%     end
% 
%     % Líneas de referencia Feddes
%     if isfield(conf.selector_in, 'Feddes')
%         if isfield(conf.selector_in.Feddes, 'P0')
%             P0 = -abs(conf.selector_in.Feddes.P0);
%             plot([time_hourly(1), time_hourly(end)], [P0, P0], ...
%                  'g--', 'LineWidth', 1.5, 'DisplayName', 'P_0 (sin anoxia)');
%         end
% 
%         if isfield(conf.selector_in.Feddes, 'POpt')
%             POpt = -abs(conf.selector_in.Feddes.POpt);
%             plot([time_hourly(1), time_hourly(end)], [POpt, POpt], ...
%                  'b--', 'LineWidth', 1.5, 'DisplayName', 'P_{opt} (óptimo)');
%         end
% 
%         if isfield(conf.selector_in.Feddes, 'P2H')
%             P2H = -abs(conf.selector_in.Feddes.P2H);
%             plot([time_hourly(1), time_hourly(end)], [P2H, P2H], ...
%                  'y--', 'LineWidth', 1.5, 'DisplayName', 'P_{2H} (inicio estrés)');
%         end
% 
%         if isfield(conf.selector_in.Feddes, 'P3')
%             P3 = -abs(conf.selector_in.Feddes.P3);
%             plot([time_hourly(1), time_hourly(end)], [P3, P3], ...
%                  'r--', 'LineWidth', 2, 'DisplayName', 'P_3 (marchitez)');
%         end
% 
%         % Etiquetas de zonas
%         P2H = abs(conf.selector_in.Feddes.P2H);
%         P3 = abs(conf.selector_in.Feddes.P3);
%         POpt = abs(conf.selector_in.Feddes.POpt);
% 
%         text(time_hourly(round(end*0.5)), -POpt/2, 'Sin estrés', ...
%              'FontSize', 10, 'Color', [0 0.5 0], 'FontWeight', 'bold', ...
%              'HorizontalAlignment', 'center', 'BackgroundColor', [1 1 1 0.7]);
% 
%         text(time_hourly(round(end*0.5)), -sqrt(P2H*P3), 'Estrés moderado', ...
%              'FontSize', 10, 'Color', [0.7 0.5 0], 'FontWeight', 'bold', ...
%              'HorizontalAlignment', 'center', 'BackgroundColor', [1 1 1 0.7]);
% 
%         text(time_hourly(round(end*0.5)), -P3*1.5, 'Estrés severo', ...
%              'FontSize', 10, 'Color', [0.7 0 0], 'FontWeight', 'bold', ...
%              'HorizontalAlignment', 'center', 'BackgroundColor', [1 1 1 0.7]);
%     end
% 
%     ylabel('h [cm]');
%     xlabel('Fecha');
%     title('Evolución de la presión matricial (Resolución Horaria)');
%     legend('Location', 'best', 'NumColumns', 2);
%     grid on;
%     xlim([time_hourly(1), time_hourly(end)]);
%     ylim([-max(10000, max(abs(h_hourly(:)))*1.2), 0]);
%     hold off;
% 
%     saveas(fig4, fullfile(plots_dir, 'theta_h_evolution_hourly.png'));
%     fprintf('   ✓ theta_h_evolution_hourly.png (resolución horaria)\n');
% end
% 
% %% ========================================================================
% %  FIGURA 5: Perfiles θ(z) HORARIOS en Zona Radicular (Interactivo)
% %  ========================================================================
% 
% fprintf('   Generando perfiles horarios de humedad (Interactivo)...\n');
% 
% % 1. SELECCIÓN DEL DÍA (Automático: día con más riego)
% Ie_series = [results.daily.Ie_mm];
% [max_Ie, idx_max_Ie] = max(Ie_series);
% day_to_plot = idx_max_Ie; 
% %day_to_plot = 74; % Descomentar para forzar un día específico
% 
% fprintf('     -> Analizando Día %d (Riego: %.1f mm)\n', day_to_plot, max_Ie);
% 
% % 2. CARGAR DATOS
% day_dir = fullfile(run_dir, 'daily_outputs', sprintf('day_%03d', day_to_plot));
% nod_file = fullfile(day_dir, 'Nod_Inf.out');
% 
% if exist(nod_file, 'file')
%     nod = hydrus.read_Nod_Inf(nod_file);
% 
%     % Filtrar tiempos (tomar las últimas 24 entradas del día)
%     if length(nod.t) > 24
%         indices_time = (length(nod.t)-23):length(nod.t); 
%     else
%         indices_time = 1:length(nod.t);
%     end
% 
%     times_day = nod.t(indices_time);
%     theta_day = nod.theta(:, indices_time);
%     z_nodes   = nod.z; 
% 
%     % 3. RECORTAR A ZONA RADICULAR
%     Zr_current_cm = results.daily(day_to_plot).Zr_cm;
%     mask_root = z_nodes >= -Zr_current_cm; % Solo nodos hasta Zr
% 
%     z_root = z_nodes(mask_root);
%     theta_root = theta_day(mask_root, :);
% 
%     % 4. GRAFICAR
%     fig5 = figure('Position', [300, 300, 1000, 700]);
%     hold on;
% 
%     % Mapa de colores (Azul claro -> Azul oscuro)
%     colors = parula(length(times_day)); 
% 
%     % Graficar las 24 curvas
%     for t = 1:length(times_day)
%         % Cálculo de la hora aproximada del día (0-24)
%         hora_frac = times_day(t); 
%         hora_aprox = (hora_frac - floor(hora_frac)) * 24;
%         if hora_aprox < 0.1, hora_aprox = 24; end % Ajuste para la hora 24
% 
%         plot(z_root, theta_root(:, t), '-', ...
%              'Color', colors(t,:), ...
%              'LineWidth', 1.5, ...
%              'DisplayName', sprintf('Hora %02.0f:00', hora_aprox));
%     end
% 
%     % Referencias
%     yline(conf.fao.theta_fc, 'g--', 'CC', 'LineWidth', 2);
%     yline(conf.fao.theta_wp, 'r--', 'PMP', 'LineWidth', 2);
% 
%     % Ejes y Títulos
%     xlabel('Profundidad [cm] (0 = Superficie)');
%     ylabel('Humedad Volumétrica \theta [m^3/m^3]');
%     title(sprintf('Evolución de Humedad en Zona Radicular (Día %d)', day_to_plot));
%     subtitle('Haz clic en la leyenda para ocultar/mostrar horas');
% 
%     grid on;
%     xlim([-Zr_current_cm, 0]); % Limitar eje X a la raíz
%     ylim([0, conf.soil.theta_s]); 
% 
%     % --- MAGIA DE LA LEYENDA INTERACTIVA ---
%     lgd = legend('Location', 'eastoutside');
%     title(lgd, 'Hora');
% 
%     % Definimos qué pasa cuando haces clic en la leyenda:
%     lgd.ItemHitFcn = @(src,event) toggle_visibility(event);
% 
%     hold off;
% 
%     fprintf('   ✓ Figura 5 generada. Haz clic en la leyenda para filtrar curvas.\n');
% else
%     warning('No hay datos para el día %d', day_to_plot);
% end
% 
% % =========================================================
% % FUNCIÓN AUXILIAR (Copia esto AL FINAL de tu main.m)
% % =========================================================
% % function toggle_visibility(event)
% %     % Esta función cambia la visibilidad de la línea al hacer clic en la leyenda
% %     if strcmp(event.Peer.Visible, 'on')
% %         event.Peer.Visible = 'off';
% %     else
% %         event.Peer.Visible = 'on';
% %     end
% % end
% 
% %% ========================================================================
% %  FIGURA 6: Precipitación y Riego (RESOLUCIÓN HORARIA)
% %  ========================================================================
% 
% fprintf('   Generando gráfico de precipitación y riego (Horario)...\n');
% 
% % 1. Concatenar series horarias de todos los días simulados
% P_hourly_all = [];
% I_hourly_all = [];
% time_hourly_all = [];
% 
% % Usamos la fecha de inicio guardada en results
% base_date = results.start_date;
% 
% for k = 1:n_completed
%     % Extraer vectores horarios del struct fao
%     if isfield(results.daily(k), 'fao') && ~isempty(results.daily(k).fao)
%         p_h = results.daily(k).fao.Prec_hourly;   % [mm/h]
%         i_h = results.daily(k).fao.riego_hourly;  % [mm/h]
%     else
%         % Fallback por si falla el guardado
%         p_h = zeros(24,1);
%         i_h = zeros(24,1);
%     end
% 
%     % Asegurar columnas
%     P_hourly_all = [P_hourly_all; p_h(:)];
%     I_hourly_all = [I_hourly_all; i_h(:)];
% end
% 
% % Generar vector de tiempo horario continuo
% % Asumimos que la simulación empieza en la hora 0 del día 1
% num_hours = length(P_hourly_all);
% time_hourly_all = base_date + hours(0:num_hours-1)';
% 
% % Calcular totales y estadísticas
% total_P = sum(P_hourly_all);
% total_Ie = sum(I_hourly_all);
% % Contar horas con eventos (no días)
% n_horas_P = sum(P_hourly_all > 0.05); % Umbral mínimo para considerar evento
% n_horas_Ie = sum(I_hourly_all > 0.05);
% 
% fig6 = figure('Position', [350, 350, 1400, 700]);
% 
% % --- SUBPLOT 1: Eventos horarios (Barras) ---
% subplot(2,1,1);
% hold on;
% 
% % Graficar Riego (Azul oscuro)
% h1 = bar(time_hourly_all, I_hourly_all, 'FaceColor', [0.2 0.5 1.0], ...
%          'EdgeColor', 'none', 'BarWidth', 1, ...
%          'DisplayName', sprintf('Riego (%d horas, %.1f mm total)', n_horas_Ie, total_Ie));
% 
% % Graficar Precipitación (Azul claro/Cian) - Usamos FaceAlpha para transparencia si se solapan
% h2 = bar(time_hourly_all, P_hourly_all, 'FaceColor', [0.4 0.8 1.0], ...
%          'EdgeColor', 'none', 'BarWidth', 1, 'FaceAlpha', 0.7, ...
%          'DisplayName', sprintf('Precipitación (%d horas, %.1f mm total)', n_horas_P, total_P));
% 
% ylabel('Intensidad [mm/h]');
% title(sprintf('Entradas de agua horarias (Total = %.1f mm)', total_P + total_Ie));
% legend([h1, h2], 'Location', 'best');
% grid on;
% xlim([time_hourly_all(1), time_hourly_all(end)]);
% 
% % Ajustar formato de fecha en eje X para que sea legible
% datetick('x', 'dd-mmm', 'keeplimits');
% hold off;
% 
% % --- SUBPLOT 2: Acumulados (Área) ---
% subplot(2,1,2);
% hold on;
% 
% P_acum = cumsum(P_hourly_all);
% Ie_acum = cumsum(I_hourly_all);
% total_acum = P_acum + Ie_acum;
% 
% % Área de precipitación (total acumulado)
% h3 = area(time_hourly_all, total_acum, 'FaceColor', [0.4 0.8 1.0], 'EdgeColor', 'none', ...
%           'FaceAlpha', 0.6, 'DisplayName', 'Precipitación acumulada');
% 
% % Área de riego (se dibuja encima/abajo según lógica, aquí representa la parte de riego del total)
% % Para visualización clara de aporte de riego, a veces es mejor 'stacked', 
% % pero aquí mantenemos el estilo "Riego por encima de 0" comparado con total.
% h4 = area(time_hourly_all, Ie_acum, 'FaceColor', [0.2 0.5 1.0], 'EdgeColor', 'none', ...
%           'FaceAlpha', 0.8, 'DisplayName', 'Riego acumulado');
% 
% % Líneas de contorno para mayor nitidez
% plot(time_hourly_all, total_acum, '-', 'Color', [0.3 0.7 0.9], 'LineWidth', 1.5, 'HandleVisibility', 'off');
% plot(time_hourly_all, Ie_acum, 'b-', 'LineWidth', 1.5, 'HandleVisibility', 'off');
% 
% ylabel('Lámina acumulada [mm]');
% xlabel('Fecha / Hora');
% title('Entradas de agua acumuladas (Evolución horaria)');
% legend([h4, h3], 'Location', 'northwest');
% grid on;
% xlim([time_hourly_all(1), time_hourly_all(end)]);
% datetick('x', 'dd-mmm', 'keeplimits');
% hold off;
% 
% saveas(fig6, fullfile(plots_dir, 'water_inputs_hourly.png'));
% fprintf('   ✓ water_inputs_hourly.png (Generado con resolución horaria)\n');
% 
% %% ========================================================================
% %  FIGURA 7: CONCENTRACIONES DE SOLUTOS - EVOLUCIÓN TEMPORAL (HORARIA)
% %  ========================================================================
% 
% fprintf('   Generando gráficos de concentraciones de solutos...\n');
% 
% % Profundidades para solutos [cm]
% z_solute_cm = conf.plots.z_solute_cm;
% 
% % Leer concentraciones horarias
% time_hourly_conc = [];
% conc1_hourly = [];  % NH4
% conc2_hourly = [];  % NO2
% conc3_hourly = [];  % NO3
% 
% for day = 1:n_completed
%     day_dir = fullfile(daily_dir, sprintf('day_%03d', day));
%     nod_file = fullfile(day_dir, 'Nod_Inf.out');
% 
%     if ~exist(nod_file, 'file')
%         continue;
%     end
% 
%     nod = hydrus.read_Nod_Inf(nod_file);
% 
%     if day > 1 && length(nod.t) > 1
%         indices = 2:length(nod.t); % Saltamos el primero
%         nod.t = nod.t(indices);
%         % Aquí lo importante es corregir .conc
%         if ~isempty(nod.conc)
%             nod.conc = nod.conc(:, indices, :);
%         end
%         % También corregimos .z si fuera variable, pero suele ser fijo
%     end
% 
%     if isempty(nod.conc)
%         continue;
%     end
% 
%     % Primera vez: encontrar índices
%     if isempty(time_hourly_conc)
%         idx_solute = zeros(size(z_solute_cm));
%         for i = 1:length(z_solute_cm)
%             [~, idx_solute(i)] = min(abs(nod.z - z_solute_cm(i)));
%         end
%     end
% 
%     t_abs = (day - 1) + nod.t;
%     time_hourly_conc = [time_hourly_conc; t_abs];
% 
%     % Extraer concentraciones
%     if size(nod.conc, 3) >= 1
%         conc1_hourly = [conc1_hourly, nod.conc(idx_solute, :, 1)];
%     end
%     if size(nod.conc, 3) >= 2
%         conc2_hourly = [conc2_hourly, nod.conc(idx_solute, :, 2)];
%     end
%     if size(nod.conc, 3) >= 3
%         conc3_hourly = [conc3_hourly, nod.conc(idx_solute, :, 3)];
%     end
% end
% 
% if ~isempty(conc1_hourly) || ~isempty(conc2_hourly) || ~isempty(conc3_hourly)
%     fig7 = figure('Position', [400, 400, 1400, 1000]);
%     colors_sol = lines(length(z_solute_cm));
% 
%     % Panel 1: NH4 (Amonio)
%     if ~isempty(conc1_hourly)
%         subplot(3,1,1)
%         hold on;
%         for i = 1:length(z_solute_cm)
%             plot(time_hourly_conc, conc1_hourly(i, :), '-', ...
%                  'LineWidth', 1.2, 'Color', colors_sol(i, :), ...
%                  'DisplayName', sprintf('z = %.0f cm', z_solute_cm(i)));
%         end
%         grid on;
%         ylabel('NH_4^+ [mg/L]');
%         title('Concentración de Amonio (NH_4^+) - Resolución Horaria');
%         legend('Location', 'best');
%         %ylim([0, 10*10^-9]);
%         xlim([time_hourly_conc(1), time_hourly_conc(end)]);
%         hold off;
%     end
% 
%     % Panel 2: NO2 (Nitrito)
%     if ~isempty(conc2_hourly)
%         subplot(3,1,2)
%         hold on;
%         for i = 1:length(z_solute_cm)
%             plot(time_hourly_conc, conc2_hourly(i, :), '-', ...
%                  'LineWidth', 1.2, 'Color', colors_sol(i, :), ...
%                  'DisplayName', sprintf('z = %.0f cm', z_solute_cm(i)));
%         end
%         grid on;
%         ylabel('NO_2^- [mg/L]');
%         title('Concentración de Nitrito (NO_2^-) - Resolución Horaria');
%         legend('Location', 'best');
%         %ylim([0, 10*10^-9]);
%         xlim([time_hourly_conc(1), time_hourly_conc(end)]);
%         hold off;
%     end
% 
%     % Panel 3: NO3 (Nitrato)
%     if ~isempty(conc3_hourly)
%         subplot(3,1,3)
%         hold on;
%         for i = 1:length(z_solute_cm)
%             plot(time_hourly_conc, conc3_hourly(i, :), '-', ...
%                  'LineWidth', 1.2, 'Color', colors_sol(i, :), ...
%                  'DisplayName', sprintf('z = %.0f cm', z_solute_cm(i)));
%         end
%         grid on;
%         ylabel('NO_3^- [mg/L]');
%         xlabel('Tiempo [días]');
%         title('Concentración de Nitrato (NO_3^-) - Resolución Horaria');
%         legend('Location', 'best');
%         %ylim([0, 10*10^-9]);
%         xlim([time_hourly_conc(1), time_hourly_conc(end)]);
%         hold off;
%     end
% 
%     saveas(fig7, fullfile(plots_dir, 'solute_concentrations_hourly.png'));
%     fprintf('   ✓ solute_concentrations_hourly.png\n');
% end
% 
% %% ========================================================================
% %  FIGURA 8: PERFILES DE CONCENTRACIONES EN DÍAS CLAVE
% %  ========================================================================
% 
% if ~isempty(conc1_hourly) || ~isempty(conc2_hourly) || ~isempty(conc3_hourly)
% 
%     % Seleccionar 5 tiempos distribuidos
%     n_times_conc = length(time_hourly_conc);
%     idx_times_conc = round(linspace(1, n_times_conc, 5));
% 
%     fig8 = figure('Position', [450, 450, 1400, 800]);
%     colors_prof = jet(5);
% 
%     % Panel 1: NH4
%     if ~isempty(conc1_hourly)
%         subplot(1,3,1)
%         hold on;
% 
%         % Leer perfiles completos de los tiempos seleccionados
%         for i = 1:length(idx_times_conc)
%             t_idx = idx_times_conc(i);
%             day_num = floor(time_hourly_conc(t_idx)) + 1;
% 
%             day_dir = fullfile(daily_dir, sprintf('day_%03d', day_num));
%             nod_file = fullfile(day_dir, 'Nod_Inf.out');
% 
%             if exist(nod_file, 'file')
%                 nod = hydrus.read_Nod_Inf(nod_file);
%                 if ~isempty(nod.conc)
%                     % Encontrar timestep dentro del día
%                     t_in_day = time_hourly_conc(t_idx) - (day_num - 1);
%                     [~, t_idx_in_day] = min(abs(nod.t - t_in_day));
% 
%                     plot(nod.conc(:, t_idx_in_day, 1), nod.z, '-', ...
%                          'LineWidth', 2, 'Color', colors_prof(i, :), ...
%                          'DisplayName', sprintf('Día %.1f', time_hourly_conc(t_idx)));
%                 end
%             end
%         end
% 
%         grid on;
%         xlabel('NH_4^+ [mg/L]');
%         ylabel('Profundidad [cm]');
%         title('Perfiles de Amonio');
%         legend('Location', 'best');
%         ylim([-100, 0]);
%         hold off;
%     end
% 
%     % Panel 2: NO2
%     if ~isempty(conc2_hourly)
%         subplot(1,3,2)
%         hold on;
% 
%         for i = 1:length(idx_times_conc)
%             t_idx = idx_times_conc(i);
%             day_num = floor(time_hourly_conc(t_idx)) + 1;
% 
%             day_dir = fullfile(daily_dir, sprintf('day_%03d', day_num));
%             nod_file = fullfile(day_dir, 'Nod_Inf.out');
% 
%             if exist(nod_file, 'file')
%                 nod = hydrus.read_Nod_Inf(nod_file);
%                 if ~isempty(nod.conc) && size(nod.conc, 3) >= 2
%                     t_in_day = time_hourly_conc(t_idx) - (day_num - 1);
%                     [~, t_idx_in_day] = min(abs(nod.t - t_in_day));
% 
%                     plot(nod.conc(:, t_idx_in_day, 2), nod.z, '-', ...
%                          'LineWidth', 2, 'Color', colors_prof(i, :), ...
%                          'DisplayName', sprintf('Día %.1f', time_hourly_conc(t_idx)));
%                 end
%             end
%         end
% 
%         grid on;
%         xlabel('NO_2^- [mg/L]');
%         ylabel('Profundidad [cm]');
%         title('Perfiles de Nitrito');
%         legend('Location', 'best');
%         ylim([-100, 0]);
%         hold off;
%     end
% 
%     % Panel 3: NO3
%     if ~isempty(conc3_hourly)
%         subplot(1,3,3)
%         hold on;
% 
%         for i = 1:length(idx_times_conc)
%             t_idx = idx_times_conc(i);
%             day_num = floor(time_hourly_conc(t_idx)) + 1;
% 
%             day_dir = fullfile(daily_dir, sprintf('day_%03d', day_num));
%             nod_file = fullfile(day_dir, 'Nod_Inf.out');
% 
%             if exist(nod_file, 'file')
%                 nod = hydrus.read_Nod_Inf(nod_file);
%                 if ~isempty(nod.conc) && size(nod.conc, 3) >= 3
%                     t_in_day = time_hourly_conc(t_idx) - (day_num - 1);
%                     [~, t_idx_in_day] = min(abs(nod.t - t_in_day));
% 
%                     plot(nod.conc(:, t_idx_in_day, 3), nod.z, '-', ...
%                          'LineWidth', 2, 'Color', colors_prof(i, :), ...
%                          'DisplayName', sprintf('Día %.1f', time_hourly_conc(t_idx)));
%                 end
%             end
%         end
% 
%         grid on;
%         xlabel('NO_3^- [mg/L]');
%         ylabel('Profundidad [cm]');
%         title('Perfiles de Nitrato');
%         legend('Location', 'best');
%         ylim([-100, 0]);
%         hold off;
%     end
% 
%     saveas(fig8, fullfile(plots_dir, 'solute_profiles.png'));
%     fprintf('   ✓ solute_profiles.png\n');
% end
% 
% %% ========================================================================
% %  FIGURA 9: LECTURAS DE SENSORES VIRTUALES (HUMEDAD VOLUMÉTRICA)
% %  ========================================================================
% 
% fprintf('   Generando gráfico de sensores virtuales...\n');
% 
% % Verificar si existen datos de sensores en el primer día
% if isfield(results.daily(1), 'sensors') && ~isempty(results.daily(1).sensors)
% 
%     % 1. Identificar configuración de sensores
%     % Asumimos que la configuración es constante para toda la simulación
%     sensors_ref = results.daily(1).sensors;
%     n_sensors_plot = length(sensors_ref);
%     sensor_ids = {sensors_ref.ID};
%     sensor_depths = [sensors_ref.Depth];
% 
%     % 2. Inicializar contenedores
%     time_hourly_sensors = [];
%     sensor_data_all = cell(1, n_sensors_plot); % Celda para acumular vectores
% 
%     % 3. Extraer datos día a día
%     for k = 1:n_completed
%         % Construir vector de tiempo horario para el día k
%         % (Fecha base 00:00 + 0h..23h)
%         t_base = results.daily(k).date;
%         t_vec = t_base + hours(0:23)';
%         time_hourly_sensors = [time_hourly_sensors; t_vec];
% 
%         % Extraer valores de cada sensor
%         day_sensors = results.daily(k).sensors;
% 
%         % Seguridad: verificar que el número de sensores no cambió
%         if length(day_sensors) == n_sensors_plot
%             for s = 1:n_sensors_plot
%                 % .values es 1x24, transponer a columna 24x1
%                 vals = day_sensors(s).values(:);
%                 sensor_data_all{s} = [sensor_data_all{s}; vals];
%             end
%         else
%             % Rellenar con NaNs si hay inconsistencia
%             for s = 1:n_sensors_plot
%                 sensor_data_all{s} = [sensor_data_all{s}; nan(24,1)];
%             end
%         end
%     end
% 
%     % 4. Generar Figura
%     fig9 = figure('Position', [500, 500, 1400, 700]);
%     hold on;
% 
%     % Colores distintos para cada sensor
%     colors_sen = lines(n_sensors_plot); 
% 
%     % Graficar series temporales
%     for s = 1:n_sensors_plot
%         plot(time_hourly_sensors, sensor_data_all{s}, '-', ...
%              'LineWidth', 1.5, 'Color', colors_sen(s,:), ...
%              'DisplayName', sprintf('%s (Prof: %.0f cm)', sensor_ids{s}, sensor_depths(s)));
%     end
% 
%     % Líneas de referencia agronómica
%     yline(conf.fao.theta_fc, 'g--', 'CC (Capacidad Campo)', ...
%           'LineWidth', 1.5, 'LabelHorizontalAlignment', 'left');
%     yline(conf.fao.theta_wp, 'r--', 'PMP (Punto Marchitez)', ...
%           'LineWidth', 1.5, 'LabelHorizontalAlignment', 'left');
% 
%     % Formato
%     ylabel('Humedad Volumétrica \theta [m^3/m^3]');
%     xlabel('Fecha / Hora');
%     title('Lecturas de Sensores de Humedad Virtuales (Resolución Horaria)');
%     legend('Location', 'best');
%     grid on;
% 
%     % Ajustar límites temporales y formato fecha
%     if ~isempty(time_hourly_sensors)
%         xlim([time_hourly_sensors(1), time_hourly_sensors(end)]);
%         datetick('x', 'dd-mmm', 'keeplimits');
%     end
% 
%     % Límites verticales lógicos (desde algo menos de WP hasta saturación)
%     ylim([max(0, conf.fao.theta_wp - 0.05), conf.soil.theta_s + 0.02]);
% 
%     hold off;
% 
%     % Guardar
%     saveas(fig9, fullfile(plots_dir, 'virtual_sensors_evolution.png'));
%     fprintf('   ✓ virtual_sensors_evolution.png\n');
% 
% else
%     fprintf('   [!] No se encontraron datos de sensores para graficar.\n');
% end

%% ========================================================================
%  FIGURA 10: VALIDACIÓN DE MODELO DE CONCENTRACIONES (CON ESTEQUIOMETRÍA)
%  ========================================================================
fprintf('Generando gráfica de validación de nutrientes...\n');

% --- [NUEVO] PASO PREVIO: AJUSTE ESTEQUIOMÉTRICO DE HYDRUS ---
% Definimos los ratios para convertir "masa equivalente de NH4" a "molécula completa"
S_NH4_to_NO2 = 46.01 / 18.04; % ~2.55
S_NH4_to_NO3 = 62.00 / 18.04; % ~3.44

% Creamos una copia para no alterar los datos originales si se volvieran a usar
h_data_plot = results_FAO.Conc_Hydrus_Avg;

% Aplicamos los factores (Soluto 1: NH4 no cambia; Soluto 2: NO2; Soluto 3: NO3)
h_data_plot(:,:,2) = h_data_plot(:,:,2) * S_NH4_to_NO2;
h_data_plot(:,:,3) = h_data_plot(:,:,3) * S_NH4_to_NO3;
% -------------------------------------------------------------

% Creamos el eje del tiempo (días y horas)
t_validar = [];
for d = 1:n_days
    t_validar = [t_validar; linspace(d-1, d, 24)'];
end

fig_val = figure('Name', 'Validación Modelo de Concentraciones vs HYDRUS', 'Units', 'normalized', 'Position', [0.1 0.1 0.8 0.8]);
nombres_N = {'Amonio (NH4)', 'Nitrito (NO2)', 'Nitrato (NO3)'};
colores_N = [0 0.447 0.741; 0.85 0.325 0.098; 0.929 0.694 0.125];

for s = 1:3
    subplot(3, 1, s);
    hold on;
    
    % Datos de HYDRUS corregidos estequiométricamente
    % Usamos 'h_data_plot' que ya tiene aplicados los factores S
    h_series = reshape(h_data_plot(:,:,s)', [], 1);
    plot(t_validar, h_series, 'k-', 'LineWidth', 2, 'DisplayName', 'HYDRUS (Ref. Estequiométrica)');
    
    % Datos de TU MODELO (Ya calculados con S en calc_concentrations.m)
    if s == 1, p_data = reshape(results_FAO.Conc_NH4_hourly', [], 1);
    elseif s == 2, p_data = reshape(results_FAO.Conc_NO2_hourly', [], 1);
    else, p_data = reshape(results_FAO.Conc_NO3_hourly', [], 1); end
    
    plot(t_validar, p_data, '--', 'Color', colores_N(s,:), 'LineWidth', 1.5, 'DisplayName', 'Tu Modelo (Balance)');
    
    ylabel('Conc [mg/L]');
    title(['Comparativa de concentración: ', nombres_N{s}]);
    grid on;
    if s == 1, legend('Location', 'best'); end
end
xlabel('Tiempo [Días]');
saveas(fig_val, fullfile(plots_dir, 'validacion_nutrientes.png'));

% %% ========================================================================
% %  FIGURA 11: COMPROBACIÓN DE CONSERVACIÓN DE MASA (EQUIVALENTES EN N)
% %  ========================================================================
% fprintf('Generando gráfica de balance de masa de Nitrógeno...\n');
% 
% % 1. Factores de conversión a Nitrógeno puro (N)
% % Dividimos por el Peso Molecular de la especie y multiplicamos por el del N (14.01)
% f_NH4_to_N = 14.01 / 18.04;
% f_NO2_to_N = 14.01 / 46.01;
% f_NO3_to_N = 14.01 / 62.00;
% 
% % 2. Convertir datos de TU MODELO a mg N/L
% n_nh4_p = reshape(results_FAO.Conc_NH4_hourly', [], 1) * f_NH4_to_N;
% n_no2_p = reshape(results_FAO.Conc_NO2_hourly', [], 1) * f_NO2_to_N;
% n_no3_p = reshape(results_FAO.Conc_NO3_hourly', [], 1) * f_NO3_to_N;
% n_total_p = n_nh4_p + n_no2_p + n_no3_p; % SUMA TOTAL N
% 
% % 3. Convertir datos de HYDRUS a mg N/L
% % (Nota: h_data_plot ya tenía el ajuste estequiométrico a molécula completa)
% n_nh4_h = reshape(h_data_plot(:,:,1)', [], 1) * f_NH4_to_N;
% n_no2_h = reshape(h_data_plot(:,:,2)', [], 1) * f_NO2_to_N;
% n_no3_h = reshape(h_data_plot(:,:,3)', [], 1) * f_NO3_to_N;
% n_total_h = n_nh4_h + n_no2_h + n_no3_h; % SUMA TOTAL N
% 
% % 4. Graficar
% fig_mass = figure('Name', 'Conservación de Masa: Equivalentes de Nitrógeno', 'Units', 'normalized', 'Position', [0.15 0.15 0.7 0.7]);
% hold on;
% 
% % Dibujamos las áreas apiladas para ver cómo el N "cambia de hucha"
% area(t_validar, [n_nh4_p, n_no2_p, n_no3_p], 'EdgeColor', 'none', 'FaceAlpha', 0.5);
% colormap([0 0.447 0.741; 0.85 0.325 0.098; 0.929 0.694 0.125]);
% 
% % Dibujamos el N Total como una línea de referencia
% h_tp = plot(t_validar, n_total_p, 'k-', 'LineWidth', 2.5, 'DisplayName', 'N Total (Tu Modelo)');
% h_th = plot(t_validar, n_total_h, 'r--', 'LineWidth', 1.5, 'DisplayName', 'N Total (HYDRUS)');
% 
% % Formato del gráfico
% ylabel('Concentración de Nitrógeno [mg N/L]');
% xlabel('Tiempo [Días]');
% title('Verificación de Balance de Masa: ¿Se conserva el Nitrógeno?');
% legend([h_tp, h_th], 'Location', 'eastoutside');
% grid on;
% box on;
% 
% % Anotación de texto para el N inicial (PhD style)
% text(t_validar(round(end/2)), n_total_p(1)*1.05, sprintf('N Total Inicial: %.2f mg N/L', n_total_p(1)), ...
%     'FontWeight', 'bold', 'HorizontalAlignment', 'center');

%% ========================================================================
%  RESUMEN FINAL
%  ========================================================================

fprintf('\n');
fprintf('═══════════════════════════════════════════════════════════════\n');
fprintf('  ARCHIVOS GENERADOS\n');
fprintf('═══════════════════════════════════════════════════════════════\n');
fprintf('Carpeta principal: %s\n\n', run_dir);

fprintf('1. Workspace completo:\n');
fprintf('   - simulation_workspace.mat (%.1f MB)\n', dir(workspace_file).bytes/1e6);
fprintf('   - results_summary.mat\n\n');

fprintf('2. Datos diarios:\n');
fprintf('   - daily_outputs/ (%d carpetas)\n\n', n_completed);

fprintf('3. Figuras generadas en plots/:\n');
fprintf('   - fao_depletion_evolution.png\n');
fprintf('   - et_components.png\n');
fprintf('   - crop_parameters.png\n');
fprintf('   - theta_h_evolution_hourly.png (NUEVO - resolución horaria)\n');
fprintf('   - theta_profiles.png\n');
fprintf('   - water_inputs.png\n');
if exist(fullfile(plots_dir, 'solute_concentrations_hourly.png'), 'file')
    fprintf('   - solute_concentrations_hourly.png (NUEVO)\n');
    fprintf('   - solute_profiles.png (NUEVO)\n');
end

fprintf('\n═══════════════════════════════════════════════════════════════\n');
fprintf('  ✨ SIMULACIÓN COMPLETADA EXITOSAMENTE ✨\n');
fprintf('═══════════════════════════════════════════════════════════════\n');
%fprintf('Tiempo total de ejecución: %.1f minutos\n', toc(tic_total)/60);
fprintf('Resultados guardados en: %s\n', run_dir);


%% Resumen final de archivos generados
fprintf('\n');
fprintf('╔═══════════════════════════════════════════════════════════════╗\n');
fprintf('║  ARCHIVOS GENERADOS                                           ║\n');
fprintf('╚═══════════════════════════════════════════════════════════════╝\n');

fprintf('Carpeta principal: %s\n\n', run_dir);

fprintf('1. Workspace completo:\n');
fprintf('   - simulation_workspace.mat (todas las variables)\n');
fprintf('   - results_summary.mat (resumen ligero)\n\n');

fprintf('2. Datos diarios:\n');
fprintf('   - daily_outputs/ (%d carpetas day_XXX)\n', n_days);
fprintf('     Cada carpeta contiene archivos HYDRUS completos\n\n');

fprintf('3. Figuras:\n');
fprintf('   - figures/ (8 figuras en formato PNG)\n');
fprintf('     Fig1: Componentes de ET\n');
fprintf('     Fig2: Balance de agua\n');
fprintf('     Fig3: Evolución de humedad (horaria)\n');
fprintf('     Fig4: Perfiles de humedad\n');
fprintf('     Fig5: Evolución de presión (horaria)\n');
fprintf('     Fig6: Perfiles de presión\n');
fprintf('     Fig7: Concentraciones de solutos (horaria)\n');
fprintf('     Fig8: Perfiles de concentraciones\n\n');

fprintf('═══════════════════════════════════════════════════════════════\n');
fprintf('  ✨ SIMULACIÓN COMPLETADA EXITOSAMENTE ✨\n');
fprintf('═══════════════════════════════════════════════════════════════\n');
%fprintf('Tiempo total de ejecución: %.1f minutos\n', execution_time/60);
fprintf('Resultados guardados en: %s\n', run_dir);

%% [12] Crear README
fprintf('\n[12] Creando documentación...\n');

readme_file = fullfile(run_dir, 'README.txt');
fid = fopen(readme_file, 'w');
fprintf(fid, '==========================================\n');
fprintf(fid, 'SIMULACIÓN DE RIEGO - RESULTADOS\n');
fprintf(fid, '==========================================\n\n');
fprintf(fid, 'ID: %s\n', run_id);
fprintf(fid, 'Fecha ejecución: %s\n\n', datestr(now));
fprintf(fid, 'CONFIGURACIÓN:\n');
fprintf(fid, '--------------\n');
fprintf(fid, 'Ubicación: %s\n', conf.cultivo.ubicacion);
fprintf(fid, 'Cultivo: %s\n', conf.cultivo.nombre);
fprintf(fid, 'Periodo: %s → %s\n', datestr(cl.t(1)), datestr(cl.t(end)));
fprintf(fid, 'Días simulados: %d\n', length(cl.t));
fprintf(fid, 'Estado: %s\n\n', ternary(simulation_ok, 'COMPLETADO', 'INTERRUMPIDO'));
fprintf(fid, 'ARCHIVOS:\n');
fprintf(fid, '---------\n');
fprintf(fid, 'results_complete.mat  - Resultados completos\n');
fprintf(fid, 'plots/                - Gráficos de resumen\n');
fprintf(fid, 'daily_outputs/        - Outputs HYDRUS respaldados\n');
fprintf(fid, 'config_used/          - Configuración usada\n');
fclose(fid);

fprintf('   ✓ README.txt creado\n');

fprintf('\n>>> SIMULACIÓN FINALIZADA <<<\n');
fprintf('Resultados en: %s\n\n', run_dir);

%% Función auxiliar
function str = ternary(condition, true_val, false_val)
    if condition
        str = true_val;
    else
        str = false_val;
    end
end

function toggle_visibility(event)
    % Esta función cambia la visibilidad de la línea al hacer clic en la leyenda
    if strcmp(event.Peer.Visible, 'on')
        event.Peer.Visible = 'off';
    else
        event.Peer.Visible = 'on';
    end
end