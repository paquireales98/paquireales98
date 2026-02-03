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
        Ie_mm = (Dr_prev_mm + T_pot_mm + E_pot_mm);
    else
        Ie_mm = 0.0;
    end
    
    % ===== DISTRIBUIR RIEGO HORARIAMENTE =====
    % Configuración de timing de riego
    if ~isfield(conf, 'riego')
        conf.riego = struct();
    end
    
    % Parámetros por defecto si no existen
    if ~isfield(conf.riego, 'hora_inicio')
        conf.riego.hora_inicio = 8;  % Comienza a las 8:00
    end
    if ~isfield(conf.riego, 'duracion_horas')
        conf.riego.duracion_horas = 2;  % Duración: 2 horas
    end
    
    hora_inicio_riego = conf.riego.hora_inicio;      % Ej: 8
    duracion_riego = conf.riego.duracion_horas;      % Ej: 2
    hora_fin_riego = hora_inicio_riego + duracion_riego;  % Ej: 10
    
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
        conf.nutrientes.cTop_NH4 = 10.0;  % [mg/L] en agua de riego
        conf.nutrientes.cTop_NO2 = 0.0;
        conf.nutrientes.cTop_NO3 = 85.0;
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

%% [11] Generar gráficos de resumen
fprintf('\n[11] Generando gráficos de resumen...\n');

plots_dir = fullfile(run_dir, 'plots');

% Extraer series temporales de resultados
n_completed = length(results.daily);
dates = [results.daily.date]';
Dr_series = [results.daily.Dr_next_mm]';
De_series = [results.daily.De_next_mm]';

% Calcular TAW y RAW para cada día (varían con Zr)
Zr_series_m = [results.daily.Zr_cm]' / 100;  % cm -> m
TAW_series = (conf.fao.theta_fc - conf.fao.theta_wp) * Zr_series_m * 1000;  % mm
%RAW_series = p_real_series .* TAW_series;  % mm
%RAW_series = conf.fao.p_base * TAW_series;
RAW_series = (conf.fao.theta_fc-theta_P2H) * Zr_series_m * 1000;
% TEW y REW son constantes (no dependen de Zr)
TEW_mm = conf.fao.TEW_mm;
REW_mm = conf.fao.REW_mm;

% Figura 1: Evolución de agotamientos FAO-56 con líneas de referencia
fig1 = figure('Position', [100, 100, 1200, 800]);

% Subplot 1: Agotamiento zona radicular (Dr)
subplot(2,1,1);
hold on;

% Áreas sombreadas para interpretación visual
fill([dates(1); dates(end); dates(end); dates(1)], ...
     [0; 0; RAW_series(end); RAW_series(1)], ...
     [0.8 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3, ...
     'DisplayName', '');  % Sin leyenda
text(dates(round(end/2)), RAW_series(round(end/2))/2, 'Sin estrés', ...
     'HorizontalAlignment', 'center', 'FontSize', 10, 'Color', [0 0.5 0]);

fill([dates(1); dates(end); dates(end); dates(1)], ...
     [RAW_series(1); RAW_series(end); TAW_series(end); TAW_series(1)], ...
     [1.0 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3, ...
     'DisplayName', '');  % Sin leyenda
text(dates(round(end/2)), (RAW_series(round(end/2)) + TAW_series(round(end/2)))/2, ...
     'Estrés moderado', 'HorizontalAlignment', 'center', 'FontSize', 10, 'Color', [0.6 0.4 0]);

% Líneas de referencia (guardar handles para ordenar leyenda)
h1 = plot(dates, TAW_series, 'r--', 'LineWidth', 1.5, ...
          'DisplayName', 'TAW (agua total disponible)');
h2 = plot(dates, RAW_series, 'g--', 'LineWidth', 1.5, ...
          'DisplayName', 'RAW (agua fácilmente disponible)');

% Serie de agotamiento Dr
h3 = plot(dates, Dr_series, 'b-', 'LineWidth', 2, ...
          'DisplayName', 'Dr (agotamiento real)');

ylabel('Agotamiento [mm]');
title('Evolución del agotamiento en zona radicular (Dr)');

% Leyenda en orden correcto (de arriba hacia abajo en el gráfico)
legend([h1, h2, h3], 'Location', 'best');
grid on;
xlim([dates(1), dates(end)]);
hold off;

% Subplot 2: Agotamiento capa superficial (De)
subplot(2,1,2);
hold on;

% Áreas sombreadas
fill([dates(1); dates(end); dates(end); dates(1)], ...
     [0; 0; REW_mm; REW_mm], ...
     [0.8 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3, ...
     'DisplayName', '');  % Sin leyenda
text(dates(round(end/2)), REW_mm/2, 'Evaporación alta', ...
     'HorizontalAlignment', 'center', 'FontSize', 10, 'Color', [0 0.5 0]);

fill([dates(1); dates(end); dates(end); dates(1)], ...
     [REW_mm; REW_mm; TEW_mm; TEW_mm], ...
     [1.0 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3, ...
     'DisplayName', '');  % Sin leyenda
text(dates(round(end/2)), (REW_mm + TEW_mm)/2, 'Evaporación reducida', ...
     'HorizontalAlignment', 'center', 'FontSize', 10, 'Color', [0.6 0.4 0]);

% Líneas de referencia (guardar handles para ordenar leyenda)
h4 = plot(dates, ones(size(dates))*TEW_mm, 'r--', 'LineWidth', 1.5, ...
          'DisplayName', 'TEW (agua total evaporable)');
h5 = plot(dates, ones(size(dates))*REW_mm, 'g--', 'LineWidth', 1.5, ...
          'DisplayName', 'REW (agua fácilmente evaporable)');

% Serie de agotamiento De
h6 = plot(dates, De_series, 'b-', 'LineWidth', 2, ...
          'DisplayName', 'De (agotamiento real)');

ylabel('Agotamiento [mm]');
xlabel('Fecha');
title('Evolución del agotamiento en capa superficial (De)');

% Leyenda en orden correcto (de arriba hacia abajo en el gráfico)
legend([h4, h5, h6], 'Location', 'best');
grid on;
xlim([dates(1), dates(end)]);
hold off;

saveas(fig1, fullfile(plots_dir, 'fao_depletion_evolution.png'));
fprintf('   ✓ fao_depletion_evolution.png (con TAW, RAW, TEW, REW)\n');

% Figura 2: Componentes de evapotranspiración
fprintf('   Generando gráfico de componentes ET...\n');

% Extraer datos de ET desde results.daily.fao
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

% Subplot 2: Comparación ET0 vs ETc_pot con área sombreada
subplot(2,1,2);
hold on;

% Crear área sombreada entre ET0 y ETc_pot
h1 = fill([dates; flipud(dates)], ...
          [ET0_series; flipud(ETc_pot_series)], ...
          [0.8 0.9 1.0], 'EdgeColor', 'none', 'FaceAlpha', 0.3, ...
          'DisplayName', 'Diferencia ET_0 - ETc_{pot}');

% Líneas principales
h2 = plot(dates, ET0_series, 'k-', 'LineWidth', 2, 'DisplayName', 'ET_0 (referencia)');
h3 = plot(dates, ETc_pot_series, 'r-', 'LineWidth', 2, 'DisplayName', 'ETc_{pot} (demanda del cultivo)');

% Calcular y mostrar estadísticas
ET0_mean = mean(ET0_series);
ETc_mean = mean(ETc_pot_series);
Kc_mean = ETc_mean / ET0_mean;

% Línea de valor medio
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
fprintf('   ✓ et_components.png (ET_0, E_pot, T_pot, ETc_pot)\n');

% Figura 3: Coeficientes de cultivo y raíces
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
%set(gca, 'YDir', 'reverse');
grid on;

subplot(3,1,3);
plot(metaK.t_daily, h_day*100, 'm-', 'LineWidth', 1.5);
ylabel('Altura [cm]');
xlabel('Fecha');
title('Altura del cultivo');
grid on;

saveas(fig3, fullfile(plots_dir, 'crop_parameters.png'));
fprintf('   ✓ crop_parameters.png\n');

% Figura 4: Contenido volumétrico y presión a diferentes profundidades
fprintf('   Generando gráfico de θ(t) y h(t) por profundidades...\n');

% Profundidades de interés [cm] - PUEDES MODIFICAR ESTAS
z_depths_cm = [5, 10, 15, 20, 25];  % ← Cambiar aquí para otras profundidades

% Extraer solo días donde se guardó theta_final y h_final
dates_saved = datetime.empty(0,1);
theta_matrix = [];  % Cada columna será θ(z) de un día
h_matrix = [];      % Cada columna será h(z) de un día
z_profile_cm = [];

for i = 1:n_completed
    if isfield(results.daily(i), 'theta_final') && ~isempty(results.daily(i).theta_final) && ...
       isfield(results.daily(i), 'h_final') && ~isempty(results.daily(i).h_final)
        
        dates_saved(end+1) = results.daily(i).date;
        theta_matrix(:, end+1) = results.daily(i).theta_final;
        h_matrix(:, end+1) = results.daily(i).h_final;
        
        % Obtener profundidades (solo necesitamos hacerlo una vez)
        if isempty(z_profile_cm)
            % Asumir dominio de PROFILE.DAT: 0 a -200 cm, 101 nodos
            z_profile_cm = linspace(0, -200, 201)';
        end
    end
end

if isempty(theta_matrix)
    warning('No hay perfiles θ guardados. Saltando gráfico de θ(t) y h(t).');
else
    % Interpolar θ y h a las profundidades de interés
    theta_at_depths = zeros(length(z_depths_cm), size(theta_matrix, 2));
    h_at_depths = zeros(length(z_depths_cm), size(h_matrix, 2));
    
    for j = 1:size(theta_matrix, 2)
        theta_at_depths(:, j) = interp1(z_profile_cm, theta_matrix(:, j), ...
                                         -z_depths_cm, 'linear', 'extrap');
        h_at_depths(:, j) = interp1(z_profile_cm, h_matrix(:, j), ...
                                     -z_depths_cm, 'linear', 'extrap');
    end
    
    % Crear figura con 2 subplots
    fig4 = figure('Position', [250, 250, 1400, 900]);
    
    %% ═══════════════════════════════════════════════════════════════════
    %  SUBPLOT 1: Contenido volumétrico θ(t)
    %% ═══════════════════════════════════════════════════════════════════
    subplot(2,1,1);
    hold on;
    
    % Líneas de referencia θ_FC y θ_WP
    h_fc = plot([dates_saved(1), dates_saved(end)], ...
                [conf.fao.theta_fc, conf.fao.theta_fc], ...
                'k--', 'LineWidth', 2, 'DisplayName', '\theta_{FC}');
    h_wp = plot([dates_saved(1), dates_saved(end)], ...
                [conf.fao.theta_wp, conf.fao.theta_wp], ...
                'k:', 'LineWidth', 2, 'DisplayName', '\theta_{WP}');
    h_P2H = plot([dates_saved(1), dates_saved(end)], ...
                [theta_P2H, theta_P2H], ...
                'k-', 'LineWidth', 2, 'DisplayName', '\theta_{P2H}');
    h_mean = plot(dates_saved, theta_mean_series, ...
                'b--', 'LineWidth', 2, 'DisplayName', '\theta_{mean}');
    % Graficar θ(t) para cada profundidad
    colors = lines(length(z_depths_cm));  % Colores automáticos
    handles_theta = [];
    
    for i = 1:length(z_depths_cm)
        h = plot(dates_saved, theta_at_depths(i, :), '-o', ...
                 'LineWidth', 1.5, 'Color', colors(i, :), 'MarkerSize', 4, ...
                 'DisplayName', sprintf('z = %.0f cm', z_depths_cm(i)));
        handles_theta(end+1) = h;
    end
    
    ylabel('\theta [m³/m³]');
    title('Evolución del contenido volumétrico de agua a diferentes profundidades');
    legend([h_fc, h_wp,h_P2H, handles_theta], 'Location', 'best', 'NumColumns', 2);
    grid on;
    xlim([dates_saved(1), dates_saved(end)]);
    ylim([max(0, conf.fao.theta_wp - 0.02), conf.soil.theta_s + 0.05]);
    hold off;
    
    %% ═══════════════════════════════════════════════════════════════════
    %  SUBPLOT 2: Presión h(t) - ESCALA LOGARÍTMICA
    %% ═══════════════════════════════════════════════════════════════════
    subplot(2,1,2);
    hold on;
    
    % Convertir presiones a valores absolutos para escala log
    h_abs_at_depths = abs(h_at_depths);
    
    % Graficar h(t) para cada profundidad (mismos colores que arriba)
    handles_h = [];

    for i = 1:length(z_depths_cm)
        % h = semilogy(dates_saved, h_abs_at_depths(i, :), '-o', ...
        %     'LineWidth', 1.5, 'Color', colors(i, :), 'MarkerSize', 4, ...
        %     'DisplayName', sprintf('z = %.0f cm', z_depths_cm(i)));
        % Escala lineal (mostrar presiones negativas)
        h = plot(dates_saved, h_at_depths(i, :), '-o', ...
            'LineWidth', 1.5, 'Color', colors(i, :), 'MarkerSize', 4, ...
            'DisplayName', sprintf('z = %.0f cm', z_depths_cm(i)));
        handles_h(end+1) = h;
    end

    % Líneas de referencia de Feddes (si están disponibles)
    if isfield(conf.selector_in, 'Feddes')
        % P0: Sin anoxia
        if isfield(conf.selector_in.Feddes, 'P0')
            P0 = -abs(conf.selector_in.Feddes.P0);
            plot([dates_saved(1), dates_saved(end)], [P0, P0], ...
                 'g--', 'LineWidth', 1.5, 'DisplayName', 'P_0 (sin anoxia)');
        end
        
        % POpt: Presión óptima
        if isfield(conf.selector_in.Feddes, 'POpt')
            POpt = -abs(conf.selector_in.Feddes.POpt);
            plot([dates_saved(1), dates_saved(end)], [POpt, POpt], ...
                 'b--', 'LineWidth', 1.5, 'DisplayName', 'P_{opt} (óptimo)');
        end
        
        % P2H: Inicio de estrés (alta demanda)
        if isfield(conf.selector_in.Feddes, 'P2H')
            P2H = -abs(conf.selector_in.Feddes.P2H);
            plot([dates_saved(1), dates_saved(end)], [P2H, P2H], ...
                 'y--', 'LineWidth', 1.5, 'DisplayName', 'P_{2H} (inicio estrés)');
        end
        
        % P3: Marchitez permanente
        if isfield(conf.selector_in.Feddes, 'P3')
            P3 = -abs(conf.selector_in.Feddes.P3);
            plot([dates_saved(1), dates_saved(end)], [P3, P3], ...
                 'r--', 'LineWidth', 2, 'DisplayName', 'P_3 (marchitez)');
        end
    end
    
    %ylabel('|h| [cm] (escala log)');
    ylabel('|h| [cm] (escala lineal)');
    xlabel('Fecha');
    title('Evolución de la presión (potencial matricial) a diferentes profundidades');
    legend('Location', 'best', 'NumColumns', 2);
    grid on;
    xlim([dates_saved(1), dates_saved(end)]);
    
    % Ajustar límites del eje Y para mejor visualización
    %ylim([1, max(10000, max(h_abs_at_depths(:))*1.2)]);
    ylim([-max(10000, max(h_abs_at_depths(:))*1.2), 0]);
    
    % Añadir etiquetas de interpretación en zonas
    yl = ylim;
    if isfield(conf.selector_in, 'Feddes') && isfield(conf.selector_in.Feddes, 'P3')
        % Zona sin estrés
        if isfield(conf.selector_in.Feddes, 'POpt')
            POpt = abs(conf.selector_in.Feddes.POpt);
            text(dates_saved(round(end*0.5)), POpt/2, 'Sin estrés', ...
                 'FontSize', 10, 'Color', [0 0.5 0], 'FontWeight', 'bold', ...
                 'HorizontalAlignment', 'center', 'BackgroundColor', [1 1 1 0.7]);
        end
        
        % Zona de estrés moderado
        if isfield(conf.selector_in.Feddes, 'P2H')
            P2H = abs(conf.selector_in.Feddes.P2H);
            P3 = abs(conf.selector_in.Feddes.P3);
            text(dates_saved(round(end*0.5)), sqrt(P2H*P3), 'Estrés moderado', ...
                 'FontSize', 10, 'Color', [0.7 0.5 0], 'FontWeight', 'bold', ...
                 'HorizontalAlignment', 'center', 'BackgroundColor', [1 1 1 0.7]);
            
            % Zona de estrés severo
            text(dates_saved(round(end*0.5)), P3*1.5, 'Estrés severo', ...
                 'FontSize', 10, 'Color', [0.7 0 0], 'FontWeight', 'bold', ...
                 'HorizontalAlignment', 'center', 'BackgroundColor', [1 1 1 0.7]);
        end
    end
    
    hold off;
    
    % Guardar figura
    saveas(fig4, fullfile(plots_dir, 'theta_h_evolution.png'));
    fprintf('   ✓ theta_h_evolution.png (θ y h a %d profundidades)\n', length(z_depths_cm));
end

% Figura 5: Perfiles θ(z) en días seleccionados
fprintf('   Generando perfiles θ(z) en días clave...\n');

if ~isempty(theta_matrix)
    % Seleccionar días representativos: inicio, 25%, 50%, 75%, final
    n_saved = size(theta_matrix, 2);
    try
        [Iemax, index_iemax] = max(Ie_series); %el último gráfico corresponderá al máximo riego
    catch except
        index_iemax = n_saved;
    end
    idx_days = unique(round([5, n_saved*0.25, n_saved*0.5, n_saved*0.75, index_iemax]));
    
    fig5 = figure('Position', [300, 300, 800, 700]);
    hold on;
    
    % Líneas de referencia verticales
    plot([conf.fao.theta_wp, conf.fao.theta_wp], [z_profile_cm(end), z_profile_cm(1)], ...
         'k:', 'LineWidth', 2, 'DisplayName', '\theta_{WP}');
    plot([conf.fao.theta_fc, conf.fao.theta_fc], [z_profile_cm(end), z_profile_cm(1)], ...
         'k--', 'LineWidth', 2, 'DisplayName', '\theta_{FC}');
    
    % Graficar perfiles de días seleccionados
    colors = lines(length(idx_days));
    for i = 1:length(idx_days)
        idx = idx_days(i);
        plot(theta_matrix(:, idx), z_profile_cm, '-o', ...
             'LineWidth', 1.5, 'Color', colors(i, :), 'MarkerSize', 3, ...
             'DisplayName', sprintf('Día %d (%s)', idx, datestr(dates_saved(idx), 'dd-mmm')));
    end
    
    % Sombrear zona radicular máxima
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
    %set(gca, 'YDir', 'reverse');
    xlim([max(0, conf.fao.theta_wp - 0.02), conf.soil.theta_s + 0.05]);
    ylim([-1.2*conf.cultivo.Zr_max*100, z_profile_cm(1)]);
    hold off;
    
    saveas(fig5, fullfile(plots_dir, 'theta_profiles.png'));
    fprintf('   ✓ theta_profiles.png (perfiles en %d días)\n', length(idx_days));
end

% Figura 6: Precipitación y Riego
fprintf('   Generando gráfico de precipitación y riego...\n');

% Extraer series de precipitación y riego
P_series = zeros(n_completed, 1);
Ie_series = zeros(n_completed, 1);

for i = 1:n_completed
    if isfield(results.daily(i), 'fao') && ~isempty(results.daily(i).fao)
        P_series(i) = results.daily(i).fao.P_mm;
    end
    Ie_series(i) = results.daily(i).Ie_mm;
end

% Calcular estadísticas
total_P = sum(P_series);
total_Ie = sum(Ie_series);
n_eventos_P = sum(P_series > 0);
n_eventos_Ie = sum(Ie_series > 0);

fig6 = figure('Position', [350, 350, 1400, 700]);

% Subplot 1: Series temporales como barras apiladas
subplot(2,1,1);
hold on;

% Gráfico de barras apiladas (riego en azul, precipitación en cyan)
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

% Subplot 2: Acumulados
subplot(2,1,2);
hold on;

% Calcular acumulados
P_acum = cumsum(P_series);
Ie_acum = cumsum(Ie_series);
total_acum = P_acum + Ie_acum;

% Graficar acumulados como áreas apiladas
h1 = area(dates, Ie_acum, 'FaceColor', [0.2 0.5 1.0], 'EdgeColor', 'none', ...
          'FaceAlpha', 0.6, 'DisplayName', 'Riego acumulado');
h2 = area(dates, total_acum, 'FaceColor', [0.4 0.8 1.0], 'EdgeColor', 'none', ...
          'FaceAlpha', 0.6, 'DisplayName', 'Precipitación acumulada');

% Líneas de contorno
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
fprintf('   ✓ water_inputs.png (precipitación + riego)\n');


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
fprintf(fid, 'Periodo: %s → %s\n', datestr(dates(1)), datestr(dates(end)));
fprintf(fid, 'Días simulados: %d\n', n_completed);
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