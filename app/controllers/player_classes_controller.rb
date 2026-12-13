class PlayerClassesController < ApplicationController
  before_action :set_player_class, only: %i[ show edit update destroy ]

  def index
    @player_classes = PlayerClass.includes(:class_level_progressions, class_features: :class_feature_unlocks).order(:name)
    @player_classes = @player_classes.where("name LIKE ?", "%#{PlayerClass.sanitize_sql_like(params[:q])}%") if params[:q].present?
    @player_classes = @player_classes.where(hit_die: params[:hit_die]) if params[:hit_die].present?
    @player_classes = @player_classes.where(spellcasting_modifier: params[:spellcasting_modifier]) if params[:spellcasting_modifier].present?

    @total_features_count = ClassFeature.count
  end

  def show
  end

  def new
    @player_class = PlayerClass.new
  end

  def edit
  end

  def create
    @player_class = PlayerClass.new(player_class_params)

    respond_to do |format|
      if @player_class.save
        format.html { redirect_to @player_class, notice: "Player class was successfully created." }
        format.json { render :show, status: :created, location: @player_class }
      else
        format.html { render :new, status: :unprocessable_entity }
        format.json { render json: @player_class.errors, status: :unprocessable_entity }
      end
    end
  end

  def update
    respond_to do |format|
      if @player_class.update(player_class_params)
        format.html { redirect_to @player_class, notice: "Player class was successfully updated." }
        format.json { render :show, status: :ok, location: @player_class }
      else
        format.html { render :edit, status: :unprocessable_entity }
        format.json { render json: @player_class.errors, status: :unprocessable_entity }
      end
    end
  end

  def destroy
    @player_class.destroy!

    respond_to do |format|
      format.html { redirect_to player_classes_path, status: :see_other, notice: "Player class was successfully destroyed." }
      format.json { head :no_content }
    end
  end

  private
    def set_player_class
      @player_class = PlayerClass.find(params.expect(:id))
    end

    def player_class_params
      params.expect(player_class: [ :name, :hit_die, :description, :spellcasting_modifier ])
    end
end
