% =========================================================================
% GUÍA DE CONFIGURACIÓN HYDRUS-1D PARA SIMULADOR DE RIEGO
% =========================================================================
%
% Este script genera los archivos de configuración base de HYDRUS-1D
% optimizados para simulación iterativa diaria con:
%   - Feddes root water uptake model
%   - Transporte de solutos (NH4, NO2, NO3)
%   - Condiciones de contorno atmosféricas
%   - Perfiles de humedad y concentración
%
% =========================================================================

function hydrus_config = generate_hydrus_template(C)
% GENERATE_HYDRUS_TEMPLATE: Crea configuración base de HYDRUS
%
% Entrada:
%   C - Estructura de configuración del simulador
%
% Salida:
%   hydrus_config - Struct con toda la configuración HYDRUS

hydrus_config = struct();

%% =========================================================================
%% 1. CONFIGURACIÓN DEL DOMINIO (SELECTOR.IN - BLOCK A)
%% =========================================================================

% Unidades (DEBEN coincidir con FAO: cm y días)
hydrus_config.LUnit = 'cm';        % Longitud
hydrus_config.TUnit = 'days';      % Tiempo  
hydrus_config.MUnit = 'mmol';      % Masa (para solutos)

% Información básica
hydrus_config.Kat = 0;             % 0 = flujo vertical uniforme (1D)
hydrus_config.MaxIt = 10;          % Iteraciones máximas por paso de tiempo
hydrus_config.TLevel = 1;          % Información de tiempo en salida
hydrus_config.KodT = -1;           % Código de unidad de tiempo (-1=días)

% Ventana temporal (IMPORTANTE: se sobrescribirá cada día)
hydrus_config.tInit = 0;           % Tiempo inicial [días]
hydrus_config.tMax = 1;            % Tiempo final [días] - SOLO 1 DÍA
hydrus_config.TPrint(1) = 0.0417;  % Impresión cada 1 hora (0.0417 días)
hydrus_config.TPrint(2) = 0.25;    % Impresión cada 6 horas
hydrus_config.TPrint(3) = 1.0;     % Impresión al final del día

%% =========================================================================
%% 2. CONDICIONES DE CONTORNO ATMOSFÉRICAS (SELECTOR.IN - BLOCK B)
%% =========================================================================

% Condición superior: Atmosférica con límites de succión
hydrus_config.kTopBC = -1;         % -1 = Atmospheric BC with surface layer
hydrus_config.qGWLF = false;       % Sin tabla freática variable

% Límites de presión
hydrus_config.hCritS = 0;          % Presión máxima superficie [cm] (encharcamiento)
hydrus_config.hCritA = -1e5;       % Succión máxima atmosférica [cm] (muy seco)

% Condición inferior: Drenaje libre
hydrus_config.kBotBC = 4;          % 4 = Free drainage (gradiente unitario)
hydrus_config.qBot = 0;            % No se usa con free drainage
hydrus_config.hBot = 0;            % No se usa con free drainage

%% =========================================================================
%% 3. ROOT WATER UPTAKE - MODELO DE FEDDES (SELECTOR.IN - BLOCK B)
%% =========================================================================

% Activar modelo de absorción de agua por raíces
hydrus_config.lWat = true;         % Simular flujo de agua
hydrus_config.lChem = true;        % Simular transporte de solutos
hydrus_config.lSink = true;        % Activar sink term (root uptake)

% Modelo de absorción: Feddes (más común y validado)
hydrus_config.RootModel = 0;       % 0 = Feddes
                                   % 1 = S-shape (van Genuchten)
                                   % 2 = Threshold

% PARÁMETROS DE FEDDES (CRÍTICOS)
% Estos valores son para LECHUGA en condiciones mediterráneas
% Ajustar según cultivo específico

feddes = struct();

% P0: Valor de presión por debajo del cual raíces empiezan a extraer agua
%     a tasa máxima potencial (sin estrés anaeróbico)
feddes.P0 = -10;          % [cm] (suelo saturado)

% POpt: Presión óptima donde no hay estrés
feddes.POpt = -25;        % [cm] (cercano a capacidad de campo)

% P2H: Presión límite para transpiración máxima (alta demanda)
%      cuando Tpot > r2H
feddes.P2H = -400;        % [cm] (estrés moderado)

% P2L: Presión límite para transpiración máxima (baja demanda)
%      cuando Tpot < r2L
feddes.P2L = -600;        % [cm] (puede extraer más agua)

% P3: Presión donde transpiración cesa (punto de marchitez)
feddes.P3 = -8000;        % [cm] (≈1500 kPa)

% r2H, r2L: Tasas de transpiración que definen demanda alta/baja
feddes.r2H = 0.5;         % [cm/día] (alta demanda)
feddes.r2L = 0.1;         % [cm/día] (baja demanda)

hydrus_config.Feddes = feddes;

% NOTA IMPORTANTE:
% Feddes funciona así:
%   - Si h > P0: reducción por anoxia (encharcamiento)
%   - Si P0 > h > POpt: sin estrés
%   - Si POpt > h > P2H/P2L: sin estrés (interpolación según Tpot)
%   - Si P2H/P2L > h > P3: reducción lineal
%   - Si h < P3: sin absorción (marchitez permanente)

%% =========================================================================
%% 4. DISTRIBUCIÓN DE RAÍCES (SELECTOR.IN - BLOCK C)
%% =========================================================================

% Modelo de distribución de raíces
hydrus_config.RootDistrModel = 0;  % 0 = función definida por usuario
                                    % 1 = modelo exponencial

% Profundidad de raíces (se actualizará diariamente)
hydrus_config.Zr_init = C.cultivo.Zr_min * 100;  % m → cm

% Parámetros de distribución (si usas modelo exponencial)
% Función: b(z) = (1 - z/Zr) / Zr  (lineal decreciente)
% O: b(z) = exp(-pz) / (1 - exp(-pZr))  (exponencial)
hydrus_config.RootDistrParam = 2.0;  % Parámetro p para exponencial

%% =========================================================================
%% 5. PARÁMETROS HIDRÁULICOS DEL SUELO (SELECTOR.IN - BLOCK D)
%% =========================================================================

% Modelo hidráulico: van Genuchten - Mualem
hydrus_config.Model = 0;           % 0 = van Genuchten-Mualem
                                   % 1 = modified van Genuchten
                                   % 2 = Brooks-Corey

soil = struct();

% Parámetros van Genuchten (de tu config.m)
soil.thr = C.soil.theta_r;         % θr [cm³/cm³]
soil.ths = C.soil.theta_s;         % θs [cm³/cm³]
soil.alpha = C.soil.alpha;         % α [1/cm]
soil.n = C.soil.n;                 % n [-]
soil.Ks = C.soil.K_sat;            % Ksat [cm/día]
soil.l = 0.5;                      % l (tortuosity parameter, típico 0.5)

hydrus_config.soil = soil;

% Histéresis (normalmente desactivada)
hydrus_config.lHyst = false;

%% =========================================================================
%% 6. TRANSPORTE DE SOLUTOS (SELECTOR.IN - BLOCK E)
%% =========================================================================

% Activar transporte de 3 solutos: NH4, NO2, NO3 % Verificar con Paqui
hydrus_config.lChem = true;
hydrus_config.NS = 3;              % Número de solutos

% SOLUTO 1: AMONIO (NH4+)
solute1 = struct();
solute1.Name = 'NH4';
solute1.Bulk_d = 1.5;              % Densidad aparente [g/cm³]
solute1.DisperL = 5.0;             % Dispersividad longitudinal [cm]
solute1.Difus_W = 0.0;             % Coef. difusión molecular agua [cm²/día]
solute1.Difus_G = 0.0;             % Coef. difusión molecular gas [cm²/día]
solute1.ChPar = [0.05, 0, 0, 0];   % [decay_NH4→NO2, 0, 0, 0]
                                    % 0.05 d⁻¹ (nitrificación)

% SOLUTO 2: NITRITO (NO2-)
solute2 = struct();
solute2.Name = 'NO2';
solute2.Bulk_d = 1.5;
solute2.DisperL = 5.0;
solute2.Difus_W = 0.0;
solute2.Difus_G = 0.0;
solute2.ChPar = [0.5, 0, 0, 0];    % [decay_NO2→NO3, 0, 0, 0]
                                    % 0.5 d⁻¹ (nitrificación rápida)

% SOLUTO 3: NITRATO (NO3-)
solute3 = struct();
solute3.Name = 'NO3';
solute3.Bulk_d = 1.5;
solute3.DisperL = 5.0;
solute3.Difus_W = 0.0;
solute3.Difus_G = 0.0;
solute3.ChPar = [0, 0, 0, 0];      % [0, 0, 0, 0] (sin degradación)

hydrus_config.solutes = {solute1, solute2, solute3};

%% =========================================================================
%% 7. DISCRETIZACIÓN DEL DOMINIO (PROFILE.DAT)
%% =========================================================================

% Profundidad total del dominio
hydrus_config.ProfileDepth = -200;  % [cm] (2 metros, negativo hacia abajo)

% Número de nodos
hydrus_config.NumNP = 201;          % 201 nodos (0, -1, -2, ..., -200 cm)

% Generar malla uniforme
z_nodes = linspace(0, hydrus_config.ProfileDepth, hydrus_config.NumNP)';
hydrus_config.z_nodes = z_nodes;

% Nodos de observación (todos los nodos, o seleccionar algunos)
hydrus_config.obs_nodes = 1:10:hydrus_config.NumNP;  % Cada 10 cm

%% =========================================================================
%% 8. CONDICIONES INICIALES (PROFILE.DAT)
%% =========================================================================

% Opción A: Presión inicial uniforme (equilibrio hidrostático)
h_init = -100;  % [cm] (succión inicial, ej: capacidad de campo)

% Calcular θ inicial usando van Genuchten
h_abs = abs(h_init);
Se = 1 / (1 + (soil.alpha * h_abs)^soil.n)^(1 - 1/soil.n);
theta_init = soil.thr + Se * (soil.ths - soil.thr);

% Perfiles iniciales
hydrus_config.h_init = ones(hydrus_config.NumNP, 1) * h_init;
hydrus_config.theta_init = ones(hydrus_config.NumNP, 1) * theta_init;

% Concentraciones iniciales de solutos [mmol/cm³] % Verificar con Paqui
hydrus_config.Conc_init = zeros(hydrus_config.NumNP, 3);
hydrus_config.Conc_init(:, 1) = 0.001;  % NH4 inicial bajo
hydrus_config.Conc_init(:, 2) = 0.0001; % NO2 inicial muy bajo
hydrus_config.Conc_init(:, 3) = 0.005;  % NO3 inicial moderado

%% =========================================================================
%% 9. OPCIONES DE SALIDA (SELECTOR.IN - BLOCK F)
%% =========================================================================

hydrus_config.lScreen = false;     % No mostrar en pantalla (modo batch)
hydrus_config.AtmInf = true;       % Escribir ATMOSPH.IN info
hydrus_config.WaterInf = true;     % Información de agua
hydrus_config.lEnter = false;      % No esperar Enter (batch mode)

% Archivos de salida críticos
hydrus_config.outputs = {
    'NOD_INF.OUT',    % Información de nodos (θ, h, K)
    'BALANCE.OUT',    % Balance de masa (crítico para cerrar loop)
    'TLEVEL.OUT',     % Información por nivel de tiempo
    'SOLUTE1.OUT',    % Concentración NH4
    'SOLUTE2.OUT',    % Concentración NO2
    'SOLUTE3.OUT'     % Concentración NO3
};

%% =========================================================================
%% 10. VALIDACIÓN DE PARÁMETROS
%% =========================================================================

fprintf('\n=== VALIDACIÓN DE CONFIGURACIÓN HYDRUS ===\n');
fprintf('Unidades: %s (longitud), %s (tiempo)\n', ...
        hydrus_config.LUnit, hydrus_config.TUnit);
fprintf('Dominio: %.1f cm, %d nodos\n', ...
        abs(hydrus_config.ProfileDepth), hydrus_config.NumNP);
fprintf('Feddes activado: P3 = %.0f cm (≈ %.0f kPa)\n', ...
        feddes.P3, abs(feddes.P3) / 10.2);
fprintf('Solutos: %d (NH4, NO2, NO3)\n', hydrus_config.NS);
fprintf('θ inicial: %.3f (h = %.0f cm)\n', theta_init, h_init);

% Verificar consistencia
assert(soil.n > 1, 'van Genuchten n debe ser > 1');
assert(soil.alpha > 0, 'van Genuchten alpha debe ser > 0');
assert(soil.Ks > 0, 'Conductividad saturada debe ser > 0');
assert(feddes.P3 < feddes.P2L, 'P3 debe ser < P2L (más negativo)');
assert(feddes.P2L < feddes.POpt, 'P2L debe ser < POpt');

fprintf('✓ Configuración validada correctamente\n\n');

end

%% =========================================================================
%% VALORES RECOMENDADOS PARA DIFERENTES CULTIVOS
%% =========================================================================
%{
LECHUGA (Lactuca sativa):
  P0 = -10 cm
  POpt = -25 cm
  P2H = -200 cm
  P2L = -800 cm
  P3 = -8000 cm (≈800 kPa)
  Zr_max = 30-40 cm

TOMATE (Solanum lycopersicum):
  P0 = -10 cm
  POpt = -33 cm (≈3.3 kPa, capacidad de campo)
  P2H = -300 cm
  P2L = -1000 cm
  P3 = -10000 cm (≈1000 kPa)
  Zr_max = 60-80 cm

PIMIENTO (Capsicum annuum):
  P0 = -10 cm
  POpt = -33 cm
  P2H = -250 cm
  P2L = -900 cm
  P3 = -9000 cm
  Zr_max = 50-70 cm

MAÍZ (Zea mays):
  P0 = -15 cm
  POpt = -33 cm
  P2H = -400 cm
  P2L = -1500 cm
  P3 = -15000 cm (≈1500 kPa)
  Zr_max = 100-150 cm

Referencias:
- Feddes et al. (1978) - "Simulation of field water use and crop yield"
- Wesseling & Feddes (2006) - "Assessing crop water productivity"
- HYDRUS-1D Technical Manual (Šimůnek et al., 2013)
%}

%% =========================================================================
%% EJEMPLO DE USO
%% =========================================================================
%{
% 1. Cargar tu configuración
load('configuraciones.mat', 'C');

% 2. Generar template HYDRUS
hydrus_config = generate_hydrus_template(C);

% 3. Guardar para uso posterior
save('hydrus_config_template.mat', 'hydrus_config');

% 4. Crear archivos físicos
template_dir = fullfile(C.paths.root_dir, 'ref_templates', 'h1d_configured');
mkdir(template_dir);

hydrus.write_SELECTOR_IN(hydrus_config, template_dir);
hydrus.write_PROFILE_DAT(hydrus_config, template_dir);
hydrus.write_ATMOSPH_IN(hydrus_config, template_dir);  % Plantilla vacía

fprintf('Template HYDRUS creado en: %s\n', template_dir);
%}