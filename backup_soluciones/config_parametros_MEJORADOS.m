% ========================================================================
% PARÁMETROS NUMÉRICOS MEJORADOS PARA config.m
% Reemplazar las líneas 72-107 en config.m
% ========================================================================
%
% OBJETIVO: Mejorar la convergencia de HYDRUS-1D y reducir errores
%           "Numerical solution has not converged in 10 consecutive time steps"
%
% CAMBIOS PRINCIPALES:
%   1. Más iteraciones máximas (20 → 30)
%   2. Tolerancia más estricta en θ (0.01 → 0.005)
%   3. Tolerancia más relajada en h (0.1 → 0.5)
%   4. Paso de tiempo más pequeño (~30 min en lugar de 1 hora)
%   5. Estrategia de ajuste de dt más conservadora
%
% ========================================================================

% --- BLOCK B: WATER FLOW INFORMATION ------------------------------------
% Parámetros de convergencia numérica

C.selector_in.maxIt  = 30;              % ✓ AUMENTADO de 20 a 30
                                        % Más iteraciones = más oportunidades de converger
                                        % Costo: ~10-15% más tiempo de cómputo por paso

C.selector_in.TolTh  = 5e-3;            % ✓ REDUCIDO de 1e-2 a 5e-3  
                                        % Tolerancia más estricta en contenido de agua
                                        % Mejora precisión y estabilidad
                                        % Alternativa conservadora: 3e-3

C.selector_in.TolH   = 0.5;             % ✓ RELAJADO de 0.1 a 0.5 cm
                                        % Tolerancia más permisiva en carga de presión
                                        % Reduce problemas con gradientes fuertes
                                        % Alternativa conservadora: 0.3

% Nota sobre las tolerancias:
% TolTh más estricto + TolH más relajado = buen balance para suelos agrícolas
% Si hay problemas persistentes, probar TolTh = 3e-3 y TolH = 1.0

% Condición de contorno inferior (sin cambios - ya es robusta)
C.bottom.mode          = 'free_drainage';  
C.bottom.head_value_cm = -15000.0;       

% Parámetros del suelo (van Genuchten-Mualem) - SIN CAMBIOS
C.soil.theta_r = 0.10;                 
C.soil.theta_s = 0.39;                 
C.soil.alpha   = 0.059;                
C.soil.n       = 1.48;                 
C.soil.K_sat   = 31.44;                
C.soil.l       = 0.5;                  

% --- BLOCK C: TIME INFORMATION ------------------------------------------
% Estrategia de paso de tiempo adaptativo MEJORADA

C.time.dt_days      = 0.02083;          % ✓ REDUCIDO de 0.0416 (~1h) a 0.02083 (~30 min)
                                        % Paso inicial más pequeño = arranque más suave
                                        % Costo: solo afecta primeros pasos de cada día

C.time.dtMin_days   = 0.00417;          % ✓ REDUCIDO de 0.0416 a 0.00417 (~6 min)
                                        % Permite pasos mucho más pequeños en caso crítico
                                        % Evita fallos cuando hay cambios bruscos

C.time.dtMax_days   = 0.04167;          % = 0.0416 (~1 hora)
                                        % Mantener paso máximo razonable
                                        % Alternativa conservadora: 0.03125 (~45 min)

C.time.DMul         = 1.2;              % ✓ REDUCIDO de 1.3 a 1.2
                                        % Factor de aumento del paso de tiempo
                                        % Crecimiento más gradual = más estable
                                        % DMul < 1.3 es recomendado para suelos complejos

C.time.DMul2        = 0.5;              % ✓ REDUCIDO de 0.7 a 0.5
                                        % Factor de reducción del paso de tiempo
                                        % Reducción más agresiva cuando hay problemas
                                        % Alternativa muy conservadora: 0.4

C.time.ItMin        = 2;                % ✓ REDUCIDO de 3 a 2
                                        % Mínimo de iteraciones antes de aumentar dt
                                        % Menos probable que aumente dt prematuramente
                                        % Evita "crecer muy rápido"

C.time.ItMax        = 5;                % ✓ REDUCIDO de 7 a 5
                                        % Máximo de iteraciones antes de reducir dt
                                        % Reduce dt más rápido cuando hay dificultades
                                        % Alternativa muy conservadora: 4

C.time.MPL          = 1;                % Sin cambios

% Tiempos de simulación (un día por ejecución)
C.time.tInit_days   = 0.0;             
C.time.tMax_days    = 1.0;             

% Impresión de resultados
C.time.lPrintD      = false;           
C.time.nPrintSteps  = 1;               
C.time.tPrintInterval = 1.0;           
C.time.TPrint_days  = 1.0;             

% ========================================================================
% NOTAS ADICIONALES PARA CASOS EXTREMOS
% ========================================================================
%
% Si después de aplicar estos cambios TODAVÍA hay problemas de convergencia
% en días específicos (por ejemplo, con eventos de riego muy grandes),
% considerar estas opciones adicionales:
%
% OPCIÓN A: Parámetros ultra-conservadores (solo para días problemáticos)
%   C.selector_in.maxIt  = 50;
%   C.selector_in.TolTh  = 3e-3;
%   C.selector_in.TolH   = 1.0;
%   C.time.dtMin_days    = 0.00208;  % ~3 min
%   C.time.DMul2         = 0.3;
%
% OPCIÓN B: Pre-acondicionamiento del perfil
%   Antes de un evento grande (riego/lluvia), hacer una "mini-simulación"
%   de 0.1 días para que el perfil se acomode gradualmente.
%
% OPCIÓN C: División de eventos grandes
%   Si el riego es >50 mm/día, dividirlo en 2-3 sub-eventos con pausas.
%
% ========================================================================
% IMPACTO EN TIEMPO DE CÓMPUTO
% ========================================================================
%
% Configuración ORIGINAL:     ~5-8 seg/día
% Configuración MEJORADA:     ~6-10 seg/día  (+20-30%)
% Configuración ULTRA:        ~10-15 seg/día (+100%)
%
% Para simulaciones de 100 días:
%   ORIGINAL: ~10 min total
%   MEJORADA: ~12-15 min total  (RECOMENDADO - buen balance)
%   ULTRA:    ~20-25 min total  (solo si hay problemas persistentes)
%
% ========================================================================

% VERIFICACIÓN DE PARÁMETROS (opcional - agregar al final de config.m)
fprintf('\n📊 Parámetros numéricos de HYDRUS configurados:\n');
fprintf('   MaxIt       = %d iteraciones\n', C.selector_in.maxIt);
fprintf('   TolTh       = %.1e [-]\n', C.selector_in.TolTh);
fprintf('   TolH        = %.2f cm\n', C.selector_in.TolH);
fprintf('   dt inicial  = %.4f días (~%.0f min)\n', C.time.dt_days, C.time.dt_days*1440);
fprintf('   dt mínimo   = %.4f días (~%.0f min)\n', C.time.dtMin_days, C.time.dtMin_days*1440);
fprintf('   dt máximo   = %.4f días (~%.0f min)\n', C.time.dtMax_days, C.time.dtMax_days*1440);
fprintf('   DMul/DMul2  = %.2f / %.2f\n', C.time.DMul, C.time.DMul2);
fprintf('   ✓ Configuración optimizada para convergencia\n\n');
