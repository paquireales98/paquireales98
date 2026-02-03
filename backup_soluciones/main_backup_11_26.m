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
    
    % Validar suma de precipitación horaria
    Prec_hourly_sum = sum(Prec_hourly);
    if abs(Prec_hourly_sum - P_mm) > 0.1  % Tolerancia 0.1 mm
        warning('Día %d: Suma Prec_hourly (%.2f) ≠ P_mm diario (%.2f)', ...
                k, Prec_hourly_sum, P_mm);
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
    
    %% ====================================================================
    %  (D) Controlador de riego - DISTRIBUCIÓN HORARIA
    %  ====================================================================
    
    % Decisión de riego (basada en balance diario)
    if Dr_prev_mm > RAW_mm
        Ie_mm = (Dr_prev_mm);
    else
        Ie_mm = 0.0;
    end
    
    % ===== DISTRIBUIR RIEGO HORARIAMENTE =====
    % Configuración de timing de riego
    if ~isfield(conf, 'riego')
        conf.riego = struct();
    end
    caudal_riego_lts = 2; % caudal en lts/hora del gotero
    area_riego = 0.5*1; % marco de plantación
    caudal_riego_mm = caudal_riego_lts/area_riego; % mm/hora
    d_riego = ceil(Ie_mm/caudal_riego_mm); % duración del riego gotero de de 2lts/hora
    % Parámetros por defecto si no existen
    if ~isfield(conf.riego, 'hora_inicio')
        conf.riego.hora_inicio = 8;  % Comienza a las 8:00
    end

    conf.riego.duracion_horas = d_riego;  % Duración: x horas

    
    hora_inicio_riego = conf.riego.hora_inicio;      % Ej: 8
    duracion_riego = conf.riego.duracion_horas;      % Ej: x
    hora_fin_riego = hora_inicio_riego + duracion_riego;  % Ej: 8+x
    
    % Vector de riego horario [mm/h] - 24x1
    riego_hourly = zeros(24, 1);
    
    if Ie_mm > 0
        % Distribuir Ie_mm uniformemente en las horas de riego
        % Horas de riego: hora_inicio_riego hasta hora_fin_riego (índices 1-based)
        idx_inicio = hora_inicio_riego + 1;  % +1 porque hora 0 es índice 1
        idx_fin = hora_fin_riego;            % hora 10 es índice 10
        
        % Validar índices
        if idx_inicio < 1, idx_inicio = 1; end
        if idx_fin > 24, idx_fin = 24; end
        
        % Intensidad de riego [mm/h]
        riego_hourly(idx_inicio:idx_fin) = Ie_mm / duracion_riego;
        
        fprintf('  → RIEGO APLICADO: %.1f mm distribuido en %d horas (%02d:00-%02d:00)\n', ...
                Ie_mm, duracion_riego, hora_inicio_riego, hora_fin_riego);
    else
        fprintf('  → Sin riego\n');
    end
    
    %% ====================================================================
    %  (E) Preparar CONCENTRACIONES HORARIAS
    %  ====================================================================
    % Las concentraciones se aplican SOLO durante el riego
    % (en la precipitación no hay nutrientes)
    
    % Concentraciones de referencia [g/cm³] o [mg/L]
    % Ajustar según tu configuración
    if ~isfield(conf, 'nutrientes')
        conf.nutrientes = struct();
        conf.nutrientes.cTop_NH4 = 0.0;  % [mol/L] en agua de riego
        conf.nutrientes.cTop_NO2 = 0.0;
        conf.nutrientes.cTop_NO3 = 0.0;
    end
    
    % Vectores de concentración horaria [mg/L] - 24x1 (para cada soluto)
    cTop1_hourly = zeros(24, 1);  % NH4
    cTop2_hourly = zeros(24, 1);  % NO2
    cTop3_hourly = zeros(24, 1);  % NO3
    
    % Aplicar concentraciones SOLO en horas de riego
    if Ie_mm > 0
        idx_riego = (riego_hourly > 0);  % Máscara booleana
        cTop1_hourly(idx_riego) = conf.nutrientes.cTop_NH4;
        cTop2_hourly(idx_riego) = conf.nutrientes.cTop_NO2;
        cTop3_hourly(idx_riego) = conf.nutrientes.cTop_NO3;
    end
    
    % Concentraciones en el fondo (boundary condition inferior)
    % Típicamente cero (free drainage)
    cBot1 = 0.0;
    cBot2 = 0.0;
    cBot3 = 0.0;
    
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
    daily_fao.hora_inicio_riego = hora_inicio_riego;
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
    
    root_data = struct();
    root_data.z_nodes = linspace(0, -200, 201)';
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
    %  (J) Actualizar balance FAO-56 (aún usa valores diarios)
    %  ====================================================================
    % NOTA: El balance FAO-56 sigue siendo diario porque el método está
    % diseñado para paso diario. HYDRUS ve los datos horarios pero
    % nosotros seguimos usando totales diarios para decisiones.

    % Aquí iría el código de step_dualkc o balance manual
    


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
    
end  % Fin del loop diario

% [10] Guardar resultados finales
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

%% ========================================================================
%  FIGURA 1: Agotamientos FAO-56 (MANTENER ESTILO ORIGINAL)
%  ========================================================================

fig1 = figure('Position', [100, 100, 1200, 800]);

% Subplot 1: Agotamiento zona radicular (Dr)
subplot(2,1,1);
hold on;

% Áreas sombreadas para interpretación visual
fill([dates(1); dates(end); dates(end); dates(1)], ...
     [0; 0; RAW_series(end); RAW_series(1)], ...
     [0.8 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3);
text(dates(round(end/2)), RAW_series(round(end/2))/2, 'Sin estrés', ...
     'HorizontalAlignment', 'center', 'FontSize', 10, 'Color', [0 0.5 0]);

fill([dates(1); dates(end); dates(end); dates(1)], ...
     [RAW_series(1); RAW_series(end); TAW_series(end); TAW_series(1)], ...
     [1.0 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3);
text(dates(round(end/2)), (RAW_series(round(end/2)) + TAW_series(round(end/2)))/2, ...
     'Estrés moderado', 'HorizontalAlignment', 'center', 'FontSize', 10, 'Color', [0.6 0.4 0]);

% Líneas de referencia
h1 = plot(dates, TAW_series, 'r--', 'LineWidth', 1.5, ...
          'DisplayName', 'TAW (agua total disponible)');
h2 = plot(dates, RAW_series, 'g--', 'LineWidth', 1.5, ...
          'DisplayName', 'RAW (agua fácilmente disponible)');
h3 = plot(dates, Dr_series, 'b-', 'LineWidth', 2, ...
          'DisplayName', 'Dr (agotamiento real)');

ylabel('Agotamiento [mm]');
title('Evolución del agotamiento en zona radicular (Dr)');
legend([h1, h2, h3], 'Location', 'best');
grid on;
xlim([dates(1), dates(end)]);
hold off;

% Subplot 2: Agotamiento capa superficial (De)
subplot(2,1,2);
hold on;

fill([dates(1); dates(end); dates(end); dates(1)], ...
     [0; 0; REW_mm; REW_mm], ...
     [0.8 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3);
text(dates(round(end/2)), REW_mm/2, 'Evaporación alta', ...
     'HorizontalAlignment', 'center', 'FontSize', 10, 'Color', [0 0.5 0]);

fill([dates(1); dates(end); dates(end); dates(1)], ...
     [REW_mm; REW_mm; TEW_mm; TEW_mm], ...
     [1.0 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3);
text(dates(round(end/2)), (REW_mm + TEW_mm)/2, 'Evaporación reducida', ...
     'HorizontalAlignment', 'center', 'FontSize', 10, 'Color', [0.6 0.4 0]);

h4 = plot(dates, ones(size(dates))*TEW_mm, 'r--', 'LineWidth', 1.5, ...
          'DisplayName', 'TEW (agua total evaporable)');
h5 = plot(dates, ones(size(dates))*REW_mm, 'g--', 'LineWidth', 1.5, ...
          'DisplayName', 'REW (agua fácilmente evaporable)');
h6 = plot(dates, De_series, 'b-', 'LineWidth', 2, ...
          'DisplayName', 'De (agotamiento real)');

ylabel('Agotamiento [mm]');
xlabel('Fecha');
title('Evolución del agotamiento en capa superficial (De)');
legend([h4, h5, h6], 'Location', 'best');
grid on;
xlim([dates(1), dates(end)]);
hold off;

saveas(fig1, fullfile(plots_dir, 'fao_depletion_evolution.png'));
fprintf('   ✓ fao_depletion_evolution.png\n');

%% ========================================================================
%  FIGURA 2: Componentes ET (MANTENER ESTILO ORIGINAL)
%  ========================================================================

fprintf('   Generando gráfico de componentes ET...\n');

ET0_series = zeros(n_completed, 1);
E_pot_series = zeros(n_completed, 1);
T_pot_series = zeros(n_completed, 1);
ETc_pot_series = zeros(n_completed, 1);

for i = 1:n_completed
    if isfield(results.daily(i), 'fao') && ~isempty(results.daily(i).fao)
        ET0_series(i) = results.daily(i).fao.ET0_mm;
        E_pot_series(i) = results.daily(i).fao.E_pot_mm;
        T_pot_series(i) = results.daily(i).fao.T_pot_mm;
        ETc_pot_series(i) = E_pot_series(i) + T_pot_series(i);
    end
end

fig2 = figure('Position', [150, 150, 1400, 700]);

% Subplot 1: Componentes individuales
subplot(2,1,1);
hold on;
plot(dates, ET0_series, 'k-', 'LineWidth', 1.5, 'DisplayName', 'ET_0 (referencia)');
plot(dates, E_pot_series, 'b-', 'LineWidth', 1.5, 'DisplayName', 'E_{pot} (evaporación potencial)');
plot(dates, T_pot_series, 'g-', 'LineWidth', 1.5, 'DisplayName', 'T_{pot} (transpiración potencial)');
plot(dates, ETc_pot_series, 'r-', 'LineWidth', 2, 'DisplayName', 'ETc_{pot} = E_{pot} + T_{pot}');
ylabel('ET [mm/día]');
title('Componentes de evapotranspiración');
legend('Location', 'best');
grid on;
xlim([dates(1), dates(end)]);
hold off;

% Subplot 2: Comparación ET0 vs ETc_pot
subplot(2,1,2);
hold on;

h1 = fill([dates; flipud(dates)], ...
          [ET0_series; flipud(ETc_pot_series)], ...
          [0.8 0.9 1.0], 'EdgeColor', 'none', 'FaceAlpha', 0.3, ...
          'DisplayName', 'Diferencia ET_0 - ETc_{pot}');

h2 = plot(dates, ET0_series, 'k-', 'LineWidth', 2, 'DisplayName', 'ET_0 (referencia)');
h3 = plot(dates, ETc_pot_series, 'r-', 'LineWidth', 2, 'DisplayName', 'ETc_{pot} (demanda del cultivo)');

ET0_mean = mean(ET0_series);
ETc_mean = mean(ETc_pot_series);
Kc_mean = ETc_mean / ET0_mean;

plot([dates(1), dates(end)], [ETc_mean, ETc_mean], 'r--', 'LineWidth', 1, ...
     'HandleVisibility', 'off');
text(dates(round(end*0.95)), ETc_mean, sprintf('Media ETc = %.2f mm/d', ETc_mean), ...
     'VerticalAlignment', 'bottom', 'HorizontalAlignment', 'right', ...
     'BackgroundColor', 'white', 'EdgeColor', 'red', 'FontSize', 9);

ylabel('ET [mm/día]');
xlabel('Fecha');
title(sprintf('Evapotranspiración: ET_0 vs ETc_{pot} (K_c medio = %.2f)', Kc_mean));
legend([h2, h3, h1], 'Location', 'best');
grid on;
xlim([dates(1), dates(end)]);
hold off;

saveas(fig2, fullfile(plots_dir, 'et_components.png'));
fprintf('   ✓ et_components.png\n');

%% ========================================================================
%  FIGURA 3: Coeficientes cultivo y raíces (MANTENER ORIGINAL)
%  ========================================================================

fig3 = figure('Position', [200, 200, 1200, 800]);

subplot(3,1,1);
plot(metaK.t_daily, Kcb_day, 'b-', 'LineWidth', 1.5); hold on;
plot(metaK.t_daily, Kcmax_day, 'r--', 'LineWidth', 1);
ylabel('Coeficiente [-]');
title('Coeficientes de cultivo');
legend('Kcb', 'Kcmax');
grid on;

subplot(3,1,2);
plot(metaK.t_daily, Zr_day_cm, 'g-', 'LineWidth', 1.5);
ylabel('Profundidad [cm]');
title('Profundidad de raíces');
grid on;

subplot(3,1,3);
plot(metaK.t_daily, h_day*100, 'm-', 'LineWidth', 1.5);
ylabel('Altura [cm]');
xlabel('Fecha');
title('Altura del cultivo');
grid on;

saveas(fig3, fullfile(plots_dir, 'crop_parameters.png'));
fprintf('   ✓ crop_parameters.png\n');

%% ========================================================================
%  FIGURA 4: θ(t) y h(t) - VERSIÓN MEJORADA CON DATOS HORARIOS
%  ========================================================================

fprintf('   Generando gráfico de θ(t) y h(t) con resolución horaria...\n');

% Profundidades de interés [cm]
z_depths_cm = [5, 10, 15, 20, 25];

%% Leer datos horarios de todos los Nod_Inf.out
daily_dir = fullfile(run_dir, 'daily_outputs');

time_hourly = [];      % Tiempo absoluto [días]
theta_hourly = [];     % [n_depths x n_timesteps]
h_hourly = [];         % [n_depths x n_timesteps]
z_profile_cm = [];

fprintf('     Leyendo datos horarios de Nod_Inf.out...\n');

for day = 1:n_completed
    day_dir = fullfile(daily_dir, sprintf('day_%03d', day));
    nod_file = fullfile(day_dir, 'Nod_Inf.out');
    
    if ~exist(nod_file, 'file')
        continue;
    end
    
    % Leer archivo completo
    nod = hydrus.read_Nod_Inf(nod_file);
    
    % Primera vez: definir profundidades y encontrar índices
    if isempty(z_profile_cm)
        z_profile_cm = nod.z;  % [cm] (ya negativos)
        
        % Encontrar índices de profundidades de interés
        idx_depths = zeros(size(z_depths_cm));
        for i = 1:length(z_depths_cm)
            [~, idx_depths(i)] = min(abs(z_profile_cm + z_depths_cm(i)));
        end
    end
    
    % Agregar tiempos (convertir a días absolutos)
    t_abs = (day - 1) + nod.t;
    time_hourly = [time_hourly; t_abs];
    
    % Extraer θ y h en profundidades de interés
    theta_hourly = [theta_hourly, nod.theta(idx_depths, :)];
    h_hourly = [h_hourly, nod.head(idx_depths, :)];
    
    if mod(day, 10) == 0
        fprintf('       Día %d/%d procesado\n', day, n_completed);
    end
end

fprintf('     ✓ Datos horarios agregados: %d timesteps totales\n', length(time_hourly));

%% Crear figura con datos horarios
if ~isempty(theta_hourly)
    fig4 = figure('Position', [250, 250, 1400, 900]);
    
    % ====================================================================
    % SUBPLOT 1: Contenido volumétrico θ(t) - RESOLUCIÓN HORARIA
    % ====================================================================
    subplot(2,1,1);
    hold on;
    
    % Líneas de referencia
    h_fc = plot([time_hourly(1), time_hourly(end)], ...
                [conf.fao.theta_fc, conf.fao.theta_fc], ...
                'k--', 'LineWidth', 2, 'DisplayName', '\theta_{FC}');
    h_wp = plot([time_hourly(1), time_hourly(end)], ...
                [conf.fao.theta_wp, conf.fao.theta_wp], ...
                'k:', 'LineWidth', 2, 'DisplayName', '\theta_{WP}');
    h_P2H = plot([time_hourly(1), time_hourly(end)], ...
                [theta_P2H, theta_P2H], ...
                'k-', 'LineWidth', 2, 'DisplayName', '\theta_{P2H}');
    
    % θ medio en zona radicular (si existe)
    % if exist('theta_mean_series', 'var') && ~isempty(theta_mean_series)
    %     h_mean = plot(dates, theta_mean_series, ...
    %                 'b--', 'LineWidth', 2, 'DisplayName', '\theta_{mean}');
    % end
    
    % Graficar evolución horaria para cada profundidad
    colors = lines(length(z_depths_cm));
    handles_theta = [];
    
    for i = 1:length(z_depths_cm)
        h = plot(time_hourly, theta_hourly(i, :), '-', ...
                 'LineWidth', 1.2, 'Color', colors(i, :), ...
                 'DisplayName', sprintf('z = %.0f cm', z_depths_cm(i)));
        handles_theta(end+1) = h;
    end
    
    ylabel('\theta [m³/m³]');
    title('Evolución del contenido volumétrico de agua (Resolución Horaria)');
    if exist('h_mean', 'var')
        legend([h_fc, h_wp, h_P2H, h_mean, handles_theta], 'Location', 'best', 'NumColumns', 2);
    else
        legend([h_fc, h_wp, h_P2H, handles_theta], 'Location', 'best', 'NumColumns', 2);
    end
    grid on;
    xlim([time_hourly(1), time_hourly(end)]);
    ylim([max(0, conf.fao.theta_wp - 0.02), conf.soil.theta_s + 0.05]);
    hold off;
    
    % ====================================================================
    % SUBPLOT 2: Presión h(t) - RESOLUCIÓN HORARIA
    % ====================================================================
    subplot(2,1,2);
    hold on;
    
    % Graficar h(t) para cada profundidad
    handles_h = [];
    
    for i = 1:length(z_depths_cm)
        h = plot(time_hourly, h_hourly(i, :), '-', ...
            'LineWidth', 1.2, 'Color', colors(i, :), ...
            'DisplayName', sprintf('z = %.0f cm', z_depths_cm(i)));
        handles_h(end+1) = h;
    end
    
    % Líneas de referencia Feddes
    if isfield(conf.selector_in, 'Feddes')
        if isfield(conf.selector_in.Feddes, 'P0')
            P0 = -abs(conf.selector_in.Feddes.P0);
            plot([time_hourly(1), time_hourly(end)], [P0, P0], ...
                 'g--', 'LineWidth', 1.5, 'DisplayName', 'P_0 (sin anoxia)');
        end
        
        if isfield(conf.selector_in.Feddes, 'POpt')
            POpt = -abs(conf.selector_in.Feddes.POpt);
            plot([time_hourly(1), time_hourly(end)], [POpt, POpt], ...
                 'b--', 'LineWidth', 1.5, 'DisplayName', 'P_{opt} (óptimo)');
        end
        
        if isfield(conf.selector_in.Feddes, 'P2H')
            P2H = -abs(conf.selector_in.Feddes.P2H);
            plot([time_hourly(1), time_hourly(end)], [P2H, P2H], ...
                 'y--', 'LineWidth', 1.5, 'DisplayName', 'P_{2H} (inicio estrés)');
        end
        
        if isfield(conf.selector_in.Feddes, 'P3')
            P3 = -abs(conf.selector_in.Feddes.P3);
            plot([time_hourly(1), time_hourly(end)], [P3, P3], ...
                 'r--', 'LineWidth', 2, 'DisplayName', 'P_3 (marchitez)');
        end
        
        % Etiquetas de zonas
        P2H = abs(conf.selector_in.Feddes.P2H);
        P3 = abs(conf.selector_in.Feddes.P3);
        POpt = abs(conf.selector_in.Feddes.POpt);
        
        text(time_hourly(round(end*0.5)), -POpt/2, 'Sin estrés', ...
             'FontSize', 10, 'Color', [0 0.5 0], 'FontWeight', 'bold', ...
             'HorizontalAlignment', 'center', 'BackgroundColor', [1 1 1 0.7]);
        
        text(time_hourly(round(end*0.5)), -sqrt(P2H*P3), 'Estrés moderado', ...
             'FontSize', 10, 'Color', [0.7 0.5 0], 'FontWeight', 'bold', ...
             'HorizontalAlignment', 'center', 'BackgroundColor', [1 1 1 0.7]);
        
        text(time_hourly(round(end*0.5)), -P3*1.5, 'Estrés severo', ...
             'FontSize', 10, 'Color', [0.7 0 0], 'FontWeight', 'bold', ...
             'HorizontalAlignment', 'center', 'BackgroundColor', [1 1 1 0.7]);
    end
    
    ylabel('h [cm]');
    xlabel('Fecha');
    title('Evolución de la presión matricial (Resolución Horaria)');
    legend('Location', 'best', 'NumColumns', 2);
    grid on;
    xlim([time_hourly(1), time_hourly(end)]);
    ylim([-max(10000, max(abs(h_hourly(:)))*1.2), 0]);
    hold off;
    
    saveas(fig4, fullfile(plots_dir, 'theta_h_evolution_hourly.png'));
    fprintf('   ✓ theta_h_evolution_hourly.png (resolución horaria)\n');
end

%% ========================================================================
%  FIGURA 5: Perfiles θ(z) (MANTENER ORIGINAL)
%  ========================================================================

fprintf('   Generando perfiles θ(z) en días clave...\n');

% Extraer perfiles finales diarios
dates_saved = datetime.empty(0,1);
theta_matrix = [];
z_profile_cm_daily = [];

for i = 1:n_completed
    if isfield(results.daily(i), 'theta_final') && ~isempty(results.daily(i).theta_final)
        dates_saved(end+1) = results.daily(i).date;
        theta_matrix(:, end+1) = results.daily(i).theta_final;
        
        if isempty(z_profile_cm_daily)
            z_profile_cm_daily = linspace(0, -200, 201)';
        end
    end
end

if ~isempty(theta_matrix)
    n_saved = size(theta_matrix, 2);
    try
        Ie_series = [results.daily.Ie_mm]';
        [~, index_iemax] = max(Ie_series);
    catch
        index_iemax = n_saved;
    end
    idx_days = unique(round([5, n_saved*0.25, n_saved*0.5, n_saved*0.75, index_iemax]));
    
    fig5 = figure('Position', [300, 300, 800, 700]);
    hold on;
    
    % Referencias
    plot([conf.fao.theta_wp, conf.fao.theta_wp], [z_profile_cm_daily(end), z_profile_cm_daily(1)], ...
         'k:', 'LineWidth', 2, 'DisplayName', '\theta_{WP}');
    plot([conf.fao.theta_fc, conf.fao.theta_fc], [z_profile_cm_daily(end), z_profile_cm_daily(1)], ...
         'k--', 'LineWidth', 2, 'DisplayName', '\theta_{FC}');
    
    % Perfiles de días seleccionados
    colors = lines(length(idx_days));
    for i = 1:length(idx_days)
        idx = idx_days(i);
        plot(theta_matrix(:, idx), z_profile_cm_daily, '-o', ...
             'LineWidth', 1.5, 'Color', colors(i, :), 'MarkerSize', 3, ...
             'DisplayName', sprintf('Día %d (%s)', idx, datestr(dates_saved(idx), 'dd-mmm')));
    end
    
    % Zona radicular
    Zr_max_cm = max([results.daily.Zr_cm]);
    fill([0, conf.fao.theta_fc + 0.1, conf.fao.theta_fc + 0.1, 0], ...
         [0, 0, -Zr_max_cm, -Zr_max_cm], ...
         [0.9 0.9 1.0], 'EdgeColor', 'none', 'FaceAlpha', 0.3, ...
         'DisplayName', 'Zona radicular');
    
    xlabel('\theta [m³/m³]');
    ylabel('Profundidad [cm]');
    title('Perfiles de contenido volumétrico de agua en días clave');
    legend('Location', 'best');
    grid on;
    xlim([max(0, conf.fao.theta_wp - 0.02), conf.soil.theta_s + 0.05]);
    ylim([-1.2*conf.cultivo.Zr_max*100, z_profile_cm_daily(1)]);
    hold off;
    
    saveas(fig5, fullfile(plots_dir, 'theta_profiles.png'));
    fprintf('   ✓ theta_profiles.png\n');
end

%% ========================================================================
%  FIGURA 6: Precipitación y Riego (MANTENER ORIGINAL)
%  ========================================================================

fprintf('   Generando gráfico de precipitación y riego...\n');

P_series = zeros(n_completed, 1);
Ie_series = zeros(n_completed, 1);

for i = 1:n_completed
    if isfield(results.daily(i), 'fao') && ~isempty(results.daily(i).fao)
        P_series(i) = results.daily(i).fao.P_mm;
    end
    Ie_series(i) = results.daily(i).Ie_mm;
end

total_P = sum(P_series);
total_Ie = sum(Ie_series);
n_eventos_P = sum(P_series > 0);
n_eventos_Ie = sum(Ie_series > 0);

fig6 = figure('Position', [350, 350, 1400, 700]);

subplot(2,1,1);
hold on;
h1 = bar(dates, Ie_series, 'FaceColor', [0.2 0.5 1.0], 'EdgeColor', 'none', ...
         'DisplayName', sprintf('Riego (%d eventos, %.1f mm total)', n_eventos_Ie, total_Ie));
h2 = bar(dates, P_series, 'FaceColor', [0.4 0.8 1.0], 'EdgeColor', 'none', ...
         'DisplayName', sprintf('Precipitación (%d eventos, %.1f mm total)', n_eventos_P, total_P));
ylabel('Lámina de agua [mm]');
title(sprintf('Entradas de agua: Precipitación + Riego (Total = %.1f mm)', total_P + total_Ie));
legend('Location', 'best');
grid on;
xlim([dates(1), dates(end)]);
hold off;

subplot(2,1,2);
hold on;
P_acum = cumsum(P_series);
Ie_acum = cumsum(Ie_series);
total_acum = P_acum + Ie_acum;

h1 = area(dates, Ie_acum, 'FaceColor', [0.2 0.5 1.0], 'EdgeColor', 'none', ...
          'FaceAlpha', 0.6, 'DisplayName', 'Riego acumulado');
h2 = area(dates, total_acum, 'FaceColor', [0.4 0.8 1.0], 'EdgeColor', 'none', ...
          'FaceAlpha', 0.6, 'DisplayName', 'Precipitación acumulada');
plot(dates, Ie_acum, 'b-', 'LineWidth', 1.5, 'HandleVisibility', 'off');
plot(dates, total_acum, 'c-', 'LineWidth', 1.5, 'HandleVisibility', 'off');

ylabel('Lámina acumulada [mm]');
xlabel('Fecha');
title('Entradas de agua acumuladas');
legend('Location', 'northwest');
grid on;
xlim([dates(1), dates(end)]);
hold off;

saveas(fig6, fullfile(plots_dir, 'water_inputs.png'));
fprintf('   ✓ water_inputs.png\n');

%% ========================================================================
%  FIGURA 7: CONCENTRACIONES DE SOLUTOS - EVOLUCIÓN TEMPORAL (HORARIA)
%  ========================================================================

fprintf('   Generando gráficos de concentraciones de solutos...\n');

% Profundidades para solutos [cm]
z_solute_cm = [-5, -10, -15, -25];

% Leer concentraciones horarias
time_hourly_conc = [];
conc1_hourly = [];  % NH4
conc2_hourly = [];  % NO2
conc3_hourly = [];  % NO3

for day = 1:n_completed
    day_dir = fullfile(daily_dir, sprintf('day_%03d', day));
    nod_file = fullfile(day_dir, 'Nod_Inf.out');
    
    if ~exist(nod_file, 'file')
        continue;
    end
    
    nod = hydrus.read_Nod_Inf(nod_file);
    
    if isempty(nod.conc)
        continue;
    end
    
    % Primera vez: encontrar índices
    if isempty(time_hourly_conc)
        idx_solute = zeros(size(z_solute_cm));
        for i = 1:length(z_solute_cm)
            [~, idx_solute(i)] = min(abs(nod.z - z_solute_cm(i)));
        end
    end
    
    t_abs = (day - 1) + nod.t;
    time_hourly_conc = [time_hourly_conc; t_abs];
    
    % Extraer concentraciones
    if size(nod.conc, 3) >= 1
        conc1_hourly = [conc1_hourly, nod.conc(idx_solute, :, 1)];
    end
    if size(nod.conc, 3) >= 2
        conc2_hourly = [conc2_hourly, nod.conc(idx_solute, :, 2)];
    end
    if size(nod.conc, 3) >= 3
        conc3_hourly = [conc3_hourly, nod.conc(idx_solute, :, 3)];
    end
end

if ~isempty(conc1_hourly) || ~isempty(conc2_hourly) || ~isempty(conc3_hourly)
    fig7 = figure('Position', [400, 400, 1400, 1000]);
    colors_sol = lines(length(z_solute_cm));
    
    % Panel 1: NH4 (Amonio)
    if ~isempty(conc1_hourly)
        subplot(3,1,1)
        hold on;
        for i = 1:length(z_solute_cm)
            plot(time_hourly_conc, conc1_hourly(i, :), '-', ...
                 'LineWidth', 1.2, 'Color', colors_sol(i, :), ...
                 'DisplayName', sprintf('z = %.0f cm', z_solute_cm(i)));
        end
        grid on;
        ylabel('NH_4^+ [mg/L]');
        title('Concentración de Amonio (NH_4^+) - Resolución Horaria');
        legend('Location', 'best');
        %ylim([0, 10*10^-9]);
        xlim([time_hourly_conc(1), time_hourly_conc(end)]);
        hold off;
    end
    
    % Panel 2: NO2 (Nitrito)
    if ~isempty(conc2_hourly)
        subplot(3,1,2)
        hold on;
        for i = 1:length(z_solute_cm)
            plot(time_hourly_conc, conc2_hourly(i, :), '-', ...
                 'LineWidth', 1.2, 'Color', colors_sol(i, :), ...
                 'DisplayName', sprintf('z = %.0f cm', z_solute_cm(i)));
        end
        grid on;
        ylabel('NO_2^- [mg/L]');
        title('Concentración de Nitrito (NO_2^-) - Resolución Horaria');
        legend('Location', 'best');
        %ylim([0, 10*10^-9]);
        xlim([time_hourly_conc(1), time_hourly_conc(end)]);
        hold off;
    end
    
    % Panel 3: NO3 (Nitrato)
    if ~isempty(conc3_hourly)
        subplot(3,1,3)
        hold on;
        for i = 1:length(z_solute_cm)
            plot(time_hourly_conc, conc3_hourly(i, :), '-', ...
                 'LineWidth', 1.2, 'Color', colors_sol(i, :), ...
                 'DisplayName', sprintf('z = %.0f cm', z_solute_cm(i)));
        end
        grid on;
        ylabel('NO_3^- [mg/L]');
        xlabel('Tiempo [días]');
        title('Concentración de Nitrato (NO_3^-) - Resolución Horaria');
        legend('Location', 'best');
        %ylim([0, 10*10^-9]);
        xlim([time_hourly_conc(1), time_hourly_conc(end)]);
        hold off;
    end
    
    saveas(fig7, fullfile(plots_dir, 'solute_concentrations_hourly.png'));
    fprintf('   ✓ solute_concentrations_hourly.png\n');
end

%% ========================================================================
%  FIGURA 8: PERFILES DE CONCENTRACIONES EN DÍAS CLAVE
%  ========================================================================

if ~isempty(conc1_hourly) || ~isempty(conc2_hourly) || ~isempty(conc3_hourly)
    
    % Seleccionar 5 tiempos distribuidos
    n_times_conc = length(time_hourly_conc);
    idx_times_conc = round(linspace(1, n_times_conc, 5));
    
    fig8 = figure('Position', [450, 450, 1400, 800]);
    colors_prof = jet(5);
    
    % Panel 1: NH4
    if ~isempty(conc1_hourly)
        subplot(1,3,1)
        hold on;
        
        % Leer perfiles completos de los tiempos seleccionados
        for i = 1:length(idx_times_conc)
            t_idx = idx_times_conc(i);
            day_num = floor(time_hourly_conc(t_idx)) + 1;
            
            day_dir = fullfile(daily_dir, sprintf('day_%03d', day_num));
            nod_file = fullfile(day_dir, 'Nod_Inf.out');
            
            if exist(nod_file, 'file')
                nod = hydrus.read_Nod_Inf(nod_file);
                if ~isempty(nod.conc)
                    % Encontrar timestep dentro del día
                    t_in_day = time_hourly_conc(t_idx) - (day_num - 1);
                    [~, t_idx_in_day] = min(abs(nod.t - t_in_day));
                    
                    plot(nod.conc(:, t_idx_in_day, 1), nod.z, '-', ...
                         'LineWidth', 2, 'Color', colors_prof(i, :), ...
                         'DisplayName', sprintf('Día %.1f', time_hourly_conc(t_idx)));
                end
            end
        end
        
        grid on;
        xlabel('NH_4^+ [mg/L]');
        ylabel('Profundidad [cm]');
        title('Perfiles de Amonio');
        legend('Location', 'best');
        ylim([-100, 0]);
        hold off;
    end
    
    % Panel 2: NO2
    if ~isempty(conc2_hourly)
        subplot(1,3,2)
        hold on;
        
        for i = 1:length(idx_times_conc)
            t_idx = idx_times_conc(i);
            day_num = floor(time_hourly_conc(t_idx)) + 1;
            
            day_dir = fullfile(daily_dir, sprintf('day_%03d', day_num));
            nod_file = fullfile(day_dir, 'Nod_Inf.out');
            
            if exist(nod_file, 'file')
                nod = hydrus.read_Nod_Inf(nod_file);
                if ~isempty(nod.conc) && size(nod.conc, 3) >= 2
                    t_in_day = time_hourly_conc(t_idx) - (day_num - 1);
                    [~, t_idx_in_day] = min(abs(nod.t - t_in_day));
                    
                    plot(nod.conc(:, t_idx_in_day, 2), nod.z, '-', ...
                         'LineWidth', 2, 'Color', colors_prof(i, :), ...
                         'DisplayName', sprintf('Día %.1f', time_hourly_conc(t_idx)));
                end
            end
        end
        
        grid on;
        xlabel('NO_2^- [mg/L]');
        ylabel('Profundidad [cm]');
        title('Perfiles de Nitrito');
        legend('Location', 'best');
        ylim([-100, 0]);
        hold off;
    end
    
    % Panel 3: NO3
    if ~isempty(conc3_hourly)
        subplot(1,3,3)
        hold on;
        
        for i = 1:length(idx_times_conc)
            t_idx = idx_times_conc(i);
            day_num = floor(time_hourly_conc(t_idx)) + 1;
            
            day_dir = fullfile(daily_dir, sprintf('day_%03d', day_num));
            nod_file = fullfile(day_dir, 'Nod_Inf.out');
            
            if exist(nod_file, 'file')
                nod = hydrus.read_Nod_Inf(nod_file);
                if ~isempty(nod.conc) && size(nod.conc, 3) >= 3
                    t_in_day = time_hourly_conc(t_idx) - (day_num - 1);
                    [~, t_idx_in_day] = min(abs(nod.t - t_in_day));
                    
                    plot(nod.conc(:, t_idx_in_day, 3), nod.z, '-', ...
                         'LineWidth', 2, 'Color', colors_prof(i, :), ...
                         'DisplayName', sprintf('Día %.1f', time_hourly_conc(t_idx)));
                end
            end
        end
        
        grid on;
        xlabel('NO_3^- [mg/L]');
        ylabel('Profundidad [cm]');
        title('Perfiles de Nitrato');
        legend('Location', 'best');
        ylim([-100, 0]);
        hold off;
    end
    
    saveas(fig8, fullfile(plots_dir, 'solute_profiles.png'));
    fprintf('   ✓ solute_profiles.png\n');
end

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